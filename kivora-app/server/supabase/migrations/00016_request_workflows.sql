-- =============================================================================
-- 00016  Request workflows: leave, attendance corrections and branch transfers
-- -----------------------------------------------------------------------------
-- Requires 00015. Safe to run more than once. Changes no existing rows.
--
-- Reviews go through SECURITY DEFINER functions instead of direct UPDATEs, so
-- the reviewer, timestamp, notification and audit entry are always recorded by
-- the server and cannot be supplied by the client.
-- Transfers are requested with the destination branch's invite code (members
-- cannot list other branches) and approved by a manager of the destination
-- branch; the move keeps exactly one active member assignment.
-- =============================================================================

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Managers of a transfer's destination may see the requester's profile;
--    requesters may see the branch they asked to move to.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.manages_user(target_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.user_branch_assignments uba
        WHERE uba.user_id = target_user_id AND public.is_branch_manager(uba.branch_id)
    )
    OR EXISTS (
        SELECT 1 FROM public.branch_membership_requests bmr
        WHERE bmr.user_id = target_user_id AND public.is_branch_manager(bmr.branch_id)
    )
    OR EXISTS (
        SELECT 1 FROM public.transfer_requests tr
        WHERE tr.user_id = target_user_id AND public.is_branch_manager(tr.target_branch_id)
    );
$$;

DROP POLICY IF EXISTS branches_select_transfer_target ON public.branches;
CREATE POLICY branches_select_transfer_target ON public.branches FOR SELECT TO authenticated
    USING (EXISTS (SELECT 1 FROM public.transfer_requests tr
                   WHERE tr.user_id = auth.uid() AND tr.target_branch_id = branches.id));

-- Reviews only through the functions below.
DROP POLICY IF EXISTS leave_requests_review ON public.leave_requests;
DROP POLICY IF EXISTS correction_requests_review ON public.correction_requests;
DROP POLICY IF EXISTS transfer_requests_review ON public.transfer_requests;
DROP POLICY IF EXISTS transfer_requests_insert_own ON public.transfer_requests;

-- Members may withdraw their own pending leave request.
DROP POLICY IF EXISTS leave_requests_delete_own_pending ON public.leave_requests;
CREATE POLICY leave_requests_delete_own_pending ON public.leave_requests FOR DELETE TO authenticated
    USING (user_id = auth.uid() AND status = 'pending');

CREATE INDEX IF NOT EXISTS idx_transfer_requests_target ON public.transfer_requests (target_branch_id, status);
CREATE INDEX IF NOT EXISTS idx_transfer_requests_user ON public.transfer_requests (user_id, created_at);

-- ---------------------------------------------------------------------------
-- 2. Leave / early-leave review
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.review_leave_request(p_request_id UUID, p_decision TEXT, p_reason TEXT DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_req public.leave_requests%ROWTYPE;
BEGIN
    IF v_uid IS NULL THEN RAISE EXCEPTION 'Please sign in again.' USING ERRCODE = '42501'; END IF;
    IF p_decision NOT IN ('approved', 'rejected') THEN
        RAISE EXCEPTION 'Decision must be approved or rejected.' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO v_req FROM public.leave_requests WHERE id = p_request_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Request not found.' USING ERRCODE = 'P0002'; END IF;
    IF NOT public.is_branch_manager(v_req.branch_id) THEN
        RAISE EXCEPTION 'Only a manager of this branch can review this request.' USING ERRCODE = '42501';
    END IF;
    IF v_req.user_id = v_uid THEN
        RAISE EXCEPTION 'You cannot review your own request.' USING ERRCODE = '42501';
    END IF;
    IF v_req.status <> 'pending' THEN
        RAISE EXCEPTION 'This request has already been %.', v_req.status USING ERRCODE = '22023';
    END IF;

    UPDATE public.leave_requests
    SET status = p_decision, decision_reason = NULLIF(TRIM(p_reason), ''),
        reviewed_by = v_uid, reviewed_at = timezone('utc', now())
    WHERE id = p_request_id
    RETURNING * INTO v_req;

    INSERT INTO public.notifications (user_id, category, title, body, data_payload)
    VALUES (v_req.user_id, 'request',
            CASE WHEN v_req.leave_type = 'early_departure' THEN 'Early leave request ' ELSE 'Leave request ' END || p_decision,
            COALESCE('Note from your manager: ' || v_req.decision_reason,
                     'Your request for ' || to_char(v_req.start_date, 'DD Mon YYYY') || ' was ' || p_decision || '.'),
            jsonb_build_object('leave_request_id', v_req.id));

    INSERT INTO public.audit_logs (actor_id, branch_id, action, target_entity, target_id, changes)
    VALUES (v_uid, v_req.branch_id, 'leave_request.' || p_decision, 'leave_requests', v_req.id,
            jsonb_build_object('status', p_decision, 'reason', v_req.decision_reason));

    RETURN jsonb_build_object('id', v_req.id, 'status', v_req.status, 'reviewed_at', v_req.reviewed_at);
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. Attendance correction review. Approval applies the proposed times to the
--    record; the original values are kept in attendance_events.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.review_correction_request(p_request_id UUID, p_decision TEXT, p_reason TEXT DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_req public.correction_requests%ROWTYPE;
    v_rec public.attendance_records%ROWTYPE;
    v_in TIMESTAMPTZ;
    v_out TIMESTAMPTZ;
BEGIN
    IF v_uid IS NULL THEN RAISE EXCEPTION 'Please sign in again.' USING ERRCODE = '42501'; END IF;
    IF p_decision NOT IN ('approved', 'rejected') THEN
        RAISE EXCEPTION 'Decision must be approved or rejected.' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO v_req FROM public.correction_requests WHERE id = p_request_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Request not found.' USING ERRCODE = 'P0002'; END IF;
    SELECT * INTO v_rec FROM public.attendance_records WHERE id = v_req.attendance_record_id FOR UPDATE;
    IF NOT public.is_branch_manager(v_rec.branch_id) THEN
        RAISE EXCEPTION 'Only a manager of this branch can review this request.' USING ERRCODE = '42501';
    END IF;
    IF v_req.user_id = v_uid THEN
        RAISE EXCEPTION 'You cannot review your own request.' USING ERRCODE = '42501';
    END IF;
    IF v_req.status <> 'pending' THEN
        RAISE EXCEPTION 'This request has already been %.', v_req.status USING ERRCODE = '22023';
    END IF;

    IF p_decision = 'approved' THEN
        v_in := COALESCE(v_req.proposed_check_in, v_rec.check_in_time);
        v_out := COALESCE(v_req.proposed_check_out, v_rec.check_out_time);
        IF v_in IS NOT NULL AND v_out IS NOT NULL AND v_out <= v_in THEN
            RAISE EXCEPTION 'The corrected check-out must be after check-in.' USING ERRCODE = '22023';
        END IF;

        INSERT INTO public.attendance_events (attendance_record_id, event_type, client_metadata)
        VALUES (v_rec.id, 'correction_applied', jsonb_build_object(
            'correction_request_id', v_req.id, 'reviewed_by', v_uid,
            'previous_check_in', v_rec.check_in_time, 'previous_check_out', v_rec.check_out_time,
            'previous_duration_seconds', v_rec.duration_seconds,
            'new_check_in', v_in, 'new_check_out', v_out));

        UPDATE public.attendance_records
        SET check_in_time = v_in, check_out_time = v_out,
            duration_seconds = CASE WHEN v_in IS NOT NULL AND v_out IS NOT NULL
                                    THEN EXTRACT(EPOCH FROM (v_out - v_in))::INTEGER ELSE duration_seconds END,
            notes = TRIM(COALESCE(notes || E'\n', '') || 'Corrected (request ' || v_req.id || ')'),
            updated_at = timezone('utc', now())
        WHERE id = v_rec.id;
    END IF;

    UPDATE public.correction_requests
    SET status = p_decision, decision_reason = NULLIF(TRIM(p_reason), ''),
        reviewed_by = v_uid, reviewed_at = timezone('utc', now())
    WHERE id = p_request_id
    RETURNING * INTO v_req;

    INSERT INTO public.notifications (user_id, category, title, body, data_payload)
    VALUES (v_req.user_id, 'request', 'Attendance correction ' || p_decision,
            COALESCE('Note from your manager: ' || v_req.decision_reason, 'Your correction request was ' || p_decision || '.'),
            jsonb_build_object('correction_request_id', v_req.id, 'attendance_record_id', v_rec.id));

    INSERT INTO public.audit_logs (actor_id, branch_id, action, target_entity, target_id, changes)
    VALUES (v_uid, v_rec.branch_id, 'correction_request.' || p_decision, 'correction_requests', v_req.id,
            jsonb_build_object('attendance_record_id', v_rec.id, 'reason', v_req.decision_reason));

    RETURN jsonb_build_object('id', v_req.id, 'status', v_req.status, 'reviewed_at', v_req.reviewed_at);
END;
$$;

-- ---------------------------------------------------------------------------
-- 4. Branch transfers
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.submit_transfer_request(p_invite_code TEXT, p_reason TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_source UUID;
    v_target RECORD;
    v_req public.transfer_requests%ROWTYPE;
BEGIN
    IF v_uid IS NULL THEN RAISE EXCEPTION 'Please sign in again.' USING ERRCODE = '42501'; END IF;
    IF COALESCE(TRIM(p_reason), '') = '' THEN
        RAISE EXCEPTION 'Please give a reason for the transfer.' USING ERRCODE = '22023';
    END IF;

    SELECT branch_id INTO v_source FROM public.user_branch_assignments
    WHERE user_id = v_uid AND role = 'member' AND is_active
    ORDER BY created_at DESC LIMIT 1;
    IF v_source IS NULL THEN
        RAISE EXCEPTION 'You need an active branch membership to request a transfer.' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_target FROM public.validate_branch_invite_code(p_invite_code) LIMIT 1;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'That invitation code was not found.' USING ERRCODE = 'P0002';
    END IF;
    IF NOT COALESCE(v_target.is_valid, FALSE) OR v_target.branch_id IS NULL THEN
        RAISE EXCEPTION 'This invitation code is %.', COALESCE(v_target.status, 'not valid') USING ERRCODE = '22023';
    END IF;
    IF v_target.branch_id = v_source THEN
        RAISE EXCEPTION 'You are already a member of that branch.' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT 1 FROM public.transfer_requests WHERE user_id = v_uid AND status = 'pending') THEN
        RAISE EXCEPTION 'You already have a pending transfer request.' USING ERRCODE = '23505';
    END IF;

    INSERT INTO public.transfer_requests (user_id, source_branch_id, target_branch_id, reason, status)
    VALUES (v_uid, v_source, v_target.branch_id, TRIM(p_reason), 'pending')
    RETURNING * INTO v_req;

    INSERT INTO public.notifications (user_id, category, title, body, data_payload)
    SELECT DISTINCT uba.user_id, 'request', 'New branch transfer request',
           'A member has asked to transfer to ' || v_target.branch_name || '.',
           jsonb_build_object('transfer_request_id', v_req.id)
    FROM public.user_branch_assignments uba
    WHERE uba.branch_id = v_target.branch_id AND uba.is_active
      AND uba.role IN ('branch_manager', 'branch_admin');

    INSERT INTO public.audit_logs (actor_id, branch_id, action, target_entity, target_id, changes)
    VALUES (v_uid, v_source, 'transfer_request.submitted', 'transfer_requests', v_req.id,
            jsonb_build_object('target_branch_id', v_target.branch_id));

    RETURN jsonb_build_object('id', v_req.id, 'status', v_req.status,
                              'target_branch_id', v_target.branch_id, 'target_branch_name', v_target.branch_name);
END;
$$;

CREATE OR REPLACE FUNCTION public.review_transfer_request(p_request_id UUID, p_decision TEXT, p_reason TEXT DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_req public.transfer_requests%ROWTYPE;
    v_status TEXT;
    v_target_name TEXT;
BEGIN
    IF v_uid IS NULL THEN RAISE EXCEPTION 'Please sign in again.' USING ERRCODE = '42501'; END IF;
    IF p_decision NOT IN ('approved', 'rejected') THEN
        RAISE EXCEPTION 'Decision must be approved or rejected.' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO v_req FROM public.transfer_requests WHERE id = p_request_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Request not found.' USING ERRCODE = 'P0002'; END IF;
    IF v_req.user_id = v_uid THEN
        RAISE EXCEPTION 'You cannot review your own request.' USING ERRCODE = '42501';
    END IF;
    IF v_req.status <> 'pending' THEN
        RAISE EXCEPTION 'This request has already been %.', v_req.status USING ERRCODE = '22023';
    END IF;
    -- The destination branch accepts members; either branch may decline.
    IF p_decision = 'approved' AND NOT public.is_branch_manager(v_req.target_branch_id) THEN
        RAISE EXCEPTION 'Only a manager of the destination branch can approve a transfer.' USING ERRCODE = '42501';
    END IF;
    IF p_decision = 'rejected' AND NOT (public.is_branch_manager(v_req.target_branch_id)
                                       OR public.is_branch_manager(v_req.source_branch_id)) THEN
        RAISE EXCEPTION 'Only a manager of either branch can decline a transfer.' USING ERRCODE = '42501';
    END IF;

    SELECT name INTO v_target_name FROM public.branches WHERE id = v_req.target_branch_id;
    v_status := CASE WHEN p_decision = 'approved' THEN 'completed' ELSE 'rejected' END;

    IF p_decision = 'approved' THEN
        -- Exactly one active member assignment afterwards; history stays with the old branch.
        UPDATE public.user_branch_assignments SET is_active = FALSE
        WHERE user_id = v_req.user_id AND role = 'member' AND is_active AND branch_id <> v_req.target_branch_id;

        UPDATE public.user_branch_assignments SET is_active = TRUE
        WHERE user_id = v_req.user_id AND role = 'member' AND branch_id = v_req.target_branch_id;
        IF NOT FOUND THEN
            INSERT INTO public.user_branch_assignments (user_id, branch_id, role, is_active, created_at)
            VALUES (v_req.user_id, v_req.target_branch_id, 'member', TRUE, timezone('utc', now()));
        END IF;
    END IF;

    UPDATE public.transfer_requests
    SET status = v_status, decision_reason = NULLIF(TRIM(p_reason), ''),
        reviewed_by = v_uid, reviewed_at = timezone('utc', now())
    WHERE id = p_request_id
    RETURNING * INTO v_req;

    INSERT INTO public.notifications (user_id, category, title, body, data_payload)
    VALUES (v_req.user_id, 'request',
            CASE WHEN v_status = 'completed' THEN 'Transfer approved' ELSE 'Transfer declined' END,
            CASE WHEN v_status = 'completed' THEN 'You are now a member of ' || COALESCE(v_target_name, 'your new branch') || '.'
                 ELSE COALESCE('Note from the manager: ' || v_req.decision_reason, 'Your transfer request was declined.') END,
            jsonb_build_object('transfer_request_id', v_req.id));

    INSERT INTO public.audit_logs (actor_id, branch_id, action, target_entity, target_id, changes)
    VALUES (v_uid, v_req.target_branch_id, 'transfer_request.' || v_status, 'transfer_requests', v_req.id,
            jsonb_build_object('source_branch_id', v_req.source_branch_id, 'target_branch_id', v_req.target_branch_id,
                               'reason', v_req.decision_reason));

    RETURN jsonb_build_object('id', v_req.id, 'status', v_req.status, 'reviewed_at', v_req.reviewed_at);
END;
$$;

-- ---------------------------------------------------------------------------
-- 5. Members can withdraw a pending request they submitted.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.cancel_transfer_request(p_request_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
BEGIN
    UPDATE public.transfer_requests SET status = 'rejected', decision_reason = 'Withdrawn by member',
        reviewed_by = auth.uid(), reviewed_at = timezone('utc', now())
    WHERE id = p_request_id AND user_id = auth.uid() AND status = 'pending';
    IF NOT FOUND THEN RAISE EXCEPTION 'No pending request to withdraw.' USING ERRCODE = 'P0002'; END IF;
END;
$$;

DO $$
DECLARE f TEXT;
BEGIN
    FOREACH f IN ARRAY ARRAY[
        'public.review_leave_request(uuid, text, text)',
        'public.review_correction_request(uuid, text, text)',
        'public.submit_transfer_request(text, text)',
        'public.review_transfer_request(uuid, text, text)',
        'public.cancel_transfer_request(uuid)'
    ] LOOP
        EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon', f);
        EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated, service_role', f);
    END LOOP;
END $$;

-- ---------------------------------------------------------------------------
-- Branch roles: optional display colour chosen in the role editor (#RRGGBB).
-- Additive and nullable; existing roles are unchanged.
-- ---------------------------------------------------------------------------
ALTER TABLE public.role_definitions ADD COLUMN IF NOT EXISTS color TEXT;
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'role_definitions_color_format') THEN
        ALTER TABLE public.role_definitions
            ADD CONSTRAINT role_definitions_color_format CHECK (color IS NULL OR color ~ '^#[0-9A-Fa-f]{6}$');
    END IF;
END
$$;

COMMIT;
NOTIFY pgrst, 'reload schema';
