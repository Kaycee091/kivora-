-- =============================================================================
-- 00020  Leave a branch, membership request history and cancelling, safer
--        role assignment, branch banner text, account deactivation.
-- -----------------------------------------------------------------------------
-- Requires 00017 (00018 and 00019 recommended). Safe to run more than once.
-- Additive: new columns, functions, a status value and an index. No user row
-- is deleted. Leaving a branch and deactivating an account end memberships
-- (is_active = false) and keep every historical record.
-- =============================================================================

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Membership requests: a "cancelled" status, one open request per branch
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    c RECORD;
BEGIN
    FOR c IN
        SELECT con.conname FROM pg_constraint con
        WHERE con.conrelid = 'public.branch_membership_requests'::regclass AND con.contype = 'c'
          AND pg_get_constraintdef(con.oid) ILIKE '%status%'
          AND pg_get_constraintdef(con.oid) NOT ILIKE '%cancelled%'
    LOOP
        EXECUTE format('ALTER TABLE public.branch_membership_requests DROP CONSTRAINT %I', c.conname);
    END LOOP;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint
                   WHERE conrelid = 'public.branch_membership_requests'::regclass
                     AND conname = 'branch_membership_requests_status_check2') THEN
        ALTER TABLE public.branch_membership_requests ADD CONSTRAINT branch_membership_requests_status_check2
            CHECK (status IN ('pending', 'approved', 'rejected', 'needs_information', 'cancelled'));
    END IF;
END $$;

-- One open request per person and branch. Only created when the existing
-- rows already satisfy it, so this never fails on (or changes) live data.
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.branch_membership_requests
        WHERE status IN ('pending', 'needs_information')
        GROUP BY user_id, branch_id HAVING count(*) > 1
    ) THEN
        CREATE UNIQUE INDEX IF NOT EXISTS uq_membership_request_open
            ON public.branch_membership_requests (user_id, branch_id)
            WHERE status IN ('pending', 'needs_information');
    END IF;
END $$;

-- The applicant withdraws their own open request.
CREATE OR REPLACE FUNCTION public.cancel_membership_request(p_request_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'You must be signed in.' USING ERRCODE = '42501';
    END IF;
    UPDATE public.branch_membership_requests
    SET status = 'cancelled', reviewed_at = timezone('utc', now())
    WHERE id = p_request_id AND user_id = auth.uid() AND status IN ('pending', 'needs_information');
    IF NOT FOUND THEN
        RAISE EXCEPTION 'This request can no longer be cancelled.' USING ERRCODE = '22023';
    END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.cancel_membership_request(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cancel_membership_request(UUID) TO authenticated;

-- The signed-in person's own requests with the branch name (they may not be
-- able to read the branch row itself once they are not a member).
CREATE OR REPLACE FUNCTION public.my_membership_requests()
RETURNS TABLE (
    id UUID,
    branch_id UUID,
    branch_name TEXT,
    status TEXT,
    decision_reason TEXT,
    created_at TIMESTAMPTZ,
    reviewed_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
    SELECT r.id, r.branch_id, COALESCE(b.display_name, b.name), r.status, r.decision_reason,
           r.created_at, r.reviewed_at
    FROM public.branch_membership_requests r
    LEFT JOIN public.branches b ON b.id = r.branch_id
    WHERE r.user_id = auth.uid()
    ORDER BY r.created_at DESC
    LIMIT 200;
$$;
REVOKE ALL ON FUNCTION public.my_membership_requests() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_membership_requests() TO authenticated;

-- ---------------------------------------------------------------------------
-- 2. Leave a branch (same effect as an admin removing the member)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.leave_branch(p_branch_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_branch TEXT;
    v_name TEXT;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'You must be signed in.' USING ERRCODE = '42501';
    END IF;
    IF public.user_manages_branch(v_uid, p_branch_id) THEN
        RAISE EXCEPTION 'Branch admins cannot leave their own branch.' USING ERRCODE = '42501';
    END IF;
    UPDATE public.user_branch_assignments
    SET is_active = FALSE, effective_to = timezone('utc', now())
    WHERE user_id = v_uid AND branch_id = p_branch_id AND role = 'member' AND is_active;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'You are not an active member of this branch.' USING ERRCODE = 'P0002';
    END IF;
    DELETE FROM public.branch_role_members WHERE user_id = v_uid AND branch_id = p_branch_id;

    SELECT COALESCE(display_name, name) INTO v_branch FROM public.branches WHERE id = p_branch_id;
    SELECT COALESCE(NULLIF(trim(full_name), ''), email) INTO v_name FROM public.profiles WHERE id = v_uid;
    INSERT INTO public.notifications (user_id, category, title, body, data_payload)
    VALUES (v_uid, 'system', 'You left the branch',
            'You are no longer a member of ' || COALESCE(v_branch, 'the branch') || '.',
            jsonb_build_object('branch_id', p_branch_id));
    -- Tell the branch admins.
    INSERT INTO public.notifications (user_id, category, title, body, data_payload)
    SELECT DISTINCT m.u, 'system', 'A member left',
           COALESCE(v_name, 'A member') || ' left ' || COALESCE(v_branch, 'the branch') || '.',
           jsonb_build_object('branch_id', p_branch_id, 'route', '/manager/members')
    FROM (
        SELECT created_by AS u FROM public.branches WHERE id = p_branch_id AND created_by IS NOT NULL
        UNION
        SELECT user_id FROM public.user_branch_assignments
        WHERE branch_id = p_branch_id AND is_active AND role IN ('branch_manager', 'branch_admin', 'web_admin')
    ) m
    WHERE m.u <> v_uid;
    INSERT INTO public.audit_logs (actor_id, branch_id, action, target_entity, target_id, changes)
    VALUES (v_uid, p_branch_id, 'member_left', 'user_branch_assignments', v_uid, '{}'::jsonb);
END;
$$;
REVOKE ALL ON FUNCTION public.leave_branch(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.leave_branch(UUID) TO authenticated;

-- ---------------------------------------------------------------------------
-- 3. Role assignment: nobody but a branch admin can give themselves a role,
--    and every assignment / removal is audited.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.handle_role_member_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_role public.role_definitions%ROWTYPE;
BEGIN
    IF TG_OP = 'INSERT' THEN
        SELECT * INTO v_role FROM public.role_definitions WHERE id = NEW.role_id;
        IF v_role.id IS NULL OR v_role.branch_id IS NULL OR v_role.branch_id <> NEW.branch_id THEN
            RAISE EXCEPTION 'This role does not belong to the branch.' USING ERRCODE = '22023';
        END IF;
        IF NOT EXISTS (SELECT 1 FROM public.user_branch_assignments
                       WHERE user_id = NEW.user_id AND branch_id = NEW.branch_id AND is_active) THEN
            RAISE EXCEPTION 'Only active branch members can be given a role.' USING ERRCODE = '22023';
        END IF;
        IF auth.uid() IS NOT NULL AND NEW.user_id = auth.uid()
           AND NOT public.is_branch_manager(NEW.branch_id) THEN
            RAISE EXCEPTION 'You cannot give yourself a role.' USING ERRCODE = '42501';
        END IF;
        NEW.assigned_by := auth.uid();
        NEW.assigned_at := timezone('utc', now());
        RETURN NEW;
    END IF;
    RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION public.handle_role_member_audit()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_row public.branch_role_members%ROWTYPE;
BEGIN
    v_row := CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
    INSERT INTO public.audit_logs (actor_id, branch_id, action, target_entity, target_id, changes)
    VALUES (auth.uid(), v_row.branch_id,
            CASE WHEN TG_OP = 'DELETE' THEN 'role.unassigned' ELSE 'role.assigned' END,
            'branch_role_members', v_row.user_id,
            jsonb_build_object('role_id', v_row.role_id));
    RETURN NULL;
END;
$$;
DROP TRIGGER IF EXISTS trg_role_member_audit ON public.branch_role_members;
CREATE TRIGGER trg_role_member_audit
    AFTER INSERT OR DELETE ON public.branch_role_members
    FOR EACH ROW EXECUTE FUNCTION public.handle_role_member_audit();

-- ---------------------------------------------------------------------------
-- 4. Home banner text per branch (NULL = the app's default text)
-- ---------------------------------------------------------------------------
ALTER TABLE public.branches ADD COLUMN IF NOT EXISTS banner_text TEXT;
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'branches_banner_text_len') THEN
        ALTER TABLE public.branches ADD CONSTRAINT branches_banner_text_len
            CHECK (banner_text IS NULL OR char_length(trim(banner_text)) BETWEEN 1 AND 120);
    END IF;
END $$;
-- Branch rows are already editable only by the branch's admins
-- (branches_update_manager), so members cannot change the banner.

-- ---------------------------------------------------------------------------
-- 5. Account deactivation (the person themselves; the Kivora server then
--    blocks sign-in and ends every session)
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    c RECORD;
BEGIN
    FOR c IN
        SELECT con.conname FROM pg_constraint con
        WHERE con.conrelid = 'public.profiles'::regclass AND con.contype = 'c'
          AND pg_get_constraintdef(con.oid) ILIKE '%account_status%'
          AND pg_get_constraintdef(con.oid) NOT ILIKE '%deactivated%'
    LOOP
        EXECUTE format('ALTER TABLE public.profiles DROP CONSTRAINT %I', c.conname);
    END LOOP;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint
                   WHERE conrelid = 'public.profiles'::regclass AND conname = 'profiles_account_status_check2') THEN
        ALTER TABLE public.profiles ADD CONSTRAINT profiles_account_status_check2
            CHECK (account_status IN ('active', 'suspended', 'pending_verification', 'archived', 'deactivated'));
    END IF;
END $$;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS deactivated_at TIMESTAMPTZ;

CREATE OR REPLACE FUNCTION public.deactivate_my_account()
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_branch TEXT;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'You must be signed in.' USING ERRCODE = '42501';
    END IF;
    -- A branch must keep at least one admin.
    SELECT COALESCE(b.display_name, b.name) INTO v_branch
    FROM public.branches b
    WHERE public.user_manages_branch(v_uid, b.id)
      AND NOT EXISTS (
          SELECT 1 FROM public.user_branch_assignments uba
          WHERE uba.branch_id = b.id AND uba.user_id <> v_uid AND uba.is_active
            AND uba.role IN ('branch_manager', 'branch_admin', 'web_admin'))
      AND (b.created_by IS NULL OR b.created_by = v_uid)
    LIMIT 1;
    IF v_branch IS NOT NULL THEN
        RAISE EXCEPTION 'You are the only admin of %. Add another admin before deactivating your account.', v_branch
            USING ERRCODE = '22023';
    END IF;

    UPDATE public.user_branch_assignments
    SET is_active = FALSE, effective_to = timezone('utc', now())
    WHERE user_id = v_uid AND is_active;
    DELETE FROM public.branch_role_members WHERE user_id = v_uid;
    UPDATE public.branch_membership_requests SET status = 'cancelled', reviewed_at = timezone('utc', now())
    WHERE user_id = v_uid AND status IN ('pending', 'needs_information');
    IF to_regclass('public.push_tokens') IS NOT NULL THEN
        EXECUTE 'DELETE FROM public.push_tokens WHERE user_id = $1' USING v_uid;
    END IF;
    PERFORM set_config('kivora.deactivating', v_uid::TEXT, true);
    UPDATE public.profiles
    SET account_status = 'deactivated', deactivated_at = timezone('utc', now())
    WHERE id = v_uid;
    PERFORM set_config('kivora.deactivating', '', true);
    INSERT INTO public.audit_logs (actor_id, action, target_entity, target_id, changes)
    VALUES (v_uid, 'account.deactivated', 'profiles', v_uid, '{}'::jsonb);
END;
$$;
REVOKE ALL ON FUNCTION public.deactivate_my_account() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.deactivate_my_account() TO authenticated;

-- Account status still cannot be changed from the app (00015's integrity
-- check). The one exception is deactivate_my_account() above, which marks the
-- caller's own row while a transaction-local flag names that same person.
CREATE OR REPLACE FUNCTION public.check_profile_update_integrity()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
BEGIN
    IF COALESCE(auth.role(), '') IN ('service_role', '') THEN
        NEW.updated_at := timezone('utc', now());
        RETURN NEW;
    END IF;
    IF NEW.account_status IS DISTINCT FROM OLD.account_status
       AND NOT (NEW.account_status = 'deactivated'
                AND OLD.id = auth.uid()
                AND current_setting('kivora.deactivating', true) = OLD.id::TEXT) THEN
        RAISE EXCEPTION 'Account status can only be changed by an administrator.';
    END IF;
    IF NEW.deactivated_at IS DISTINCT FROM OLD.deactivated_at
       AND current_setting('kivora.deactivating', true) IS DISTINCT FROM OLD.id::TEXT THEN
        RAISE EXCEPTION 'Account status can only be changed by an administrator.';
    END IF;
    IF NEW.email IS DISTINCT FROM OLD.email THEN
        RAISE EXCEPTION 'Email address cannot be changed from the app.';
    END IF;
    NEW.updated_at := timezone('utc', now());
    RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.check_profile_update_integrity() FROM PUBLIC, anon, authenticated;

COMMIT;
