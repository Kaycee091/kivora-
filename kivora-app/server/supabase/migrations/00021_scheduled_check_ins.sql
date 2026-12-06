-- 00021  Scheduled check-ins
--
-- Check-in is only possible inside a session an admin published for the
-- branch ("Manage Check-Ins"), from its start time until its end time, judged
-- by the database clock. The open-ended "Daily Attendance" check-in is gone.
--
-- Reuses schedule_sessions (session_kind = 'verification'), session_assignments
-- and attendance_records. Existing rows are kept as they are; nothing is
-- deleted. Safe to run more than once.
--
-- Status of a check-in session (server time):
--   cancelled  status = 'cancelled'
--   upcoming   now() <  start_time
--   active     start_time <= now() < end_time
--   expired    now() >= end_time

-- ---------------------------------------------------------------------------
-- 1. Constraints and indexes
-- ---------------------------------------------------------------------------
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'schedule_sessions_time_order') THEN
        -- NOT VALID: checked for every new or changed row, old rows are left alone.
        ALTER TABLE public.schedule_sessions ADD CONSTRAINT schedule_sessions_time_order
            CHECK (end_time > start_time) NOT VALID;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'schedule_sessions_check_in_title') THEN
        ALTER TABLE public.schedule_sessions ADD CONSTRAINT schedule_sessions_check_in_title
            CHECK (session_kind <> 'verification' OR char_length(trim(title)) BETWEEN 1 AND 120) NOT VALID;
    END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_sessions_check_in_end
    ON public.schedule_sessions (branch_id, end_time) WHERE session_kind = 'verification';
CREATE INDEX IF NOT EXISTS idx_attendance_records_session
    ON public.attendance_records (session_id) WHERE check_in_time IS NOT NULL;
-- attendance_records already has UNIQUE (session_id, user_id): one check-in per
-- person per session. session_assignments has UNIQUE (session_id, user_id).

-- ---------------------------------------------------------------------------
-- 2. Helpers
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.check_in_state(p_status TEXT, p_start TIMESTAMPTZ, p_end TIMESTAMPTZ)
RETURNS TEXT
LANGUAGE sql
STABLE
SET search_path = public, pg_temp
AS $$
    SELECT CASE WHEN p_status = 'cancelled' THEN 'cancelled'
                WHEN now() < p_start THEN 'upcoming'
                WHEN now() < p_end THEN 'active'
                ELSE 'expired' END;
$$;
GRANT EXECUTE ON FUNCTION public.check_in_state(TEXT, TIMESTAMPTZ, TIMESTAMPTZ) TO authenticated;

-- "Mon 07 Dec, 09:00–10:00 (Africa/Lagos)" in the branch's time zone.
CREATE OR REPLACE FUNCTION public.branch_time_range_text(p_branch_id UUID, p_start TIMESTAMPTZ, p_end TIMESTAMPTZ)
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
    SELECT to_char(p_start AT TIME ZONE tz, 'Dy DD Mon, HH24:MI') || '–'
           || CASE WHEN (p_start AT TIME ZONE tz)::date = (p_end AT TIME ZONE tz)::date
                   THEN to_char(p_end AT TIME ZONE tz, 'HH24:MI')
                   ELSE to_char(p_end AT TIME ZONE tz, 'Dy DD Mon, HH24:MI') END
           || ' (' || tz || ')'
    FROM (SELECT COALESCE(b.timezone, 'UTC') AS tz FROM public.branches b WHERE b.id = p_branch_id) x;
$$;
REVOKE ALL ON FUNCTION public.branch_time_range_text(UUID, TIMESTAMPTZ, TIMESTAMPTZ) FROM PUBLIC, anon, authenticated;

-- Whether a person may check in to a session: chosen for it, or the session is
-- for all members and they are an active member of its branch.
CREATE OR REPLACE FUNCTION public.check_in_session_is_for(p_session_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.schedule_sessions s
        WHERE s.id = p_session_id AND s.session_kind = 'verification'
          AND EXISTS (SELECT 1 FROM public.user_branch_assignments uba
                      WHERE uba.user_id = p_user_id AND uba.branch_id = s.branch_id AND uba.is_active)
          AND (EXISTS (SELECT 1 FROM public.session_assignments a
                       WHERE a.session_id = s.id AND a.user_id = p_user_id)
               OR (s.includes_all_members
                   AND EXISTS (SELECT 1 FROM public.user_branch_assignments uba
                               WHERE uba.user_id = p_user_id AND uba.branch_id = s.branch_id
                                 AND uba.is_active AND uba.role = 'member')))
    );
$$;
REVOKE ALL ON FUNCTION public.check_in_session_is_for(UUID, UUID) FROM PUBLIC, anon, authenticated;

-- Everyone expected at a session: the people chosen when it was published or
-- edited, every member who had joined before it ended when it is for all
-- members, and anyone who checked in. While a session can still be attended,
-- people who are no longer in the branch are left out.
CREATE OR REPLACE FUNCTION public.check_in_session_people(p_session_id UUID)
RETURNS TABLE (user_id UUID)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
    WITH s AS (SELECT * FROM public.schedule_sessions WHERE id = p_session_id AND session_kind = 'verification'),
    checked AS (SELECT r.user_id FROM public.attendance_records r
                WHERE r.session_id = p_session_id AND r.check_in_time IS NOT NULL),
    candidates AS (
        SELECT a.user_id FROM public.session_assignments a WHERE a.session_id = p_session_id
        UNION
        SELECT uba.user_id FROM s JOIN public.user_branch_assignments uba
            ON uba.branch_id = s.branch_id AND uba.role = 'member' AND uba.is_active AND uba.created_at < s.end_time
        WHERE s.includes_all_members
    )
    SELECT c.user_id FROM candidates c, s
    WHERE s.status = 'cancelled' OR s.end_time <= now()
       OR EXISTS (SELECT 1 FROM public.user_branch_assignments uba
                  WHERE uba.user_id = c.user_id AND uba.branch_id = s.branch_id AND uba.is_active)
    UNION
    SELECT checked.user_id FROM checked;
$$;
REVOKE ALL ON FUNCTION public.check_in_session_people(UUID) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. Session integrity: enforced for every writer, including direct table
--    updates by admins. Expired sessions cannot be extended or reactivated,
--    cancelled sessions cannot be reopened or changed, sessions stay in their
--    branch.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.check_schedule_session_update()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
    IF NEW.branch_id <> OLD.branch_id THEN
        RAISE EXCEPTION 'A session cannot be moved to another branch.' USING ERRCODE = '42501';
    END IF;
    IF NEW.session_kind <> OLD.session_kind THEN
        RAISE EXCEPTION 'The kind of a session cannot be changed.' USING ERRCODE = '42501';
    END IF;
    IF OLD.status = 'cancelled' THEN
        IF NEW.status <> 'cancelled' THEN
            RAISE EXCEPTION 'A cancelled session cannot be reopened.' USING ERRCODE = '55000';
        END IF;
        IF OLD.session_kind = 'verification'
           AND (NEW.title, NEW.start_time, NEW.end_time, NEW.notes, NEW.includes_all_members, NEW.cancel_reason)
               IS DISTINCT FROM
               (OLD.title, OLD.start_time, OLD.end_time, OLD.notes, OLD.includes_all_members, OLD.cancel_reason) THEN
            RAISE EXCEPTION 'This check-in session was cancelled and can no longer be changed.' USING ERRCODE = '55000';
        END IF;
    END IF;
    IF OLD.session_kind = 'verification' THEN
        IF OLD.end_time <= now() THEN
            IF (NEW.start_time, NEW.end_time) IS DISTINCT FROM (OLD.start_time, OLD.end_time) THEN
                RAISE EXCEPTION 'This check-in session has ended; its times can no longer change.' USING ERRCODE = '55000';
            END IF;
            IF NEW.status = 'cancelled' AND OLD.status <> 'cancelled' THEN
                RAISE EXCEPTION 'This check-in session has already ended.' USING ERRCODE = '55000';
            END IF;
        ELSE
            IF OLD.start_time <= now() AND NEW.start_time <> OLD.start_time THEN
                RAISE EXCEPTION 'This check-in session has started; its start time can no longer change.' USING ERRCODE = '55000';
            END IF;
            IF NEW.end_time <> OLD.end_time AND NEW.end_time <= now() THEN
                RAISE EXCEPTION 'The end time must be in the future.' USING ERRCODE = '22023';
            END IF;
        END IF;
    END IF;
    RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_schedule_session_integrity ON public.schedule_sessions;
CREATE TRIGGER trg_schedule_session_integrity
    BEFORE UPDATE ON public.schedule_sessions
    FOR EACH ROW EXECUTE FUNCTION public.check_schedule_session_update();

-- A check-in session must not be created already over.
CREATE OR REPLACE FUNCTION public.check_schedule_session_insert()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
    IF NEW.session_kind = 'verification' AND NEW.end_time <= now() THEN
        RAISE EXCEPTION 'The end time must be in the future.' USING ERRCODE = '22023';
    END IF;
    RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_schedule_session_insert ON public.schedule_sessions;
CREATE TRIGGER trg_schedule_session_insert
    BEFORE INSERT ON public.schedule_sessions
    FOR EACH ROW EXECUTE FUNCTION public.check_schedule_session_insert();

-- A check-in record stays with the session, person and branch it was created
-- for. Admins may still review it (status, notes, verification result), and
-- approved correction requests may still fix its times.
CREATE OR REPLACE FUNCTION public.check_attendance_record_update()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
    IF NEW.session_id <> OLD.session_id OR NEW.user_id <> OLD.user_id OR NEW.branch_id <> OLD.branch_id THEN
        RAISE EXCEPTION 'The session, person and branch of an attendance record cannot be changed.'
            USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_attendance_record_integrity ON public.attendance_records;
CREATE TRIGGER trg_attendance_record_integrity
    BEFORE UPDATE ON public.attendance_records
    FOR EACH ROW EXECUTE FUNCTION public.check_attendance_record_update();

-- ---------------------------------------------------------------------------
-- 4. Publish, edit, cancel (admins, or people an admin gave the
--    "schedules.create_session" permission)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.save_verification_session(
    p_branch_id UUID,
    p_title TEXT,
    p_starts_at TIMESTAMPTZ,
    p_ends_at TIMESTAMPTZ,
    p_member_ids UUID[] DEFAULT NULL,
    p_notes TEXT DEFAULT NULL,
    p_session_id UUID DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_session public.schedule_sessions%ROWTYPE;
    v_members UUID[];
    v_old UUID[] := ARRAY[]::UUID[];
    v_title TEXT := trim(COALESCE(p_title, ''));
    v_when TEXT;
    v_changed BOOLEAN := FALSE;
    v_payload JSONB;
BEGIN
    IF v_uid IS NULL OR NOT public.has_branch_permission(p_branch_id, 'schedules.create_session') THEN
        RAISE EXCEPTION 'You do not have permission to manage check-ins.' USING ERRCODE = '42501';
    END IF;
    IF char_length(v_title) NOT BETWEEN 1 AND 120 THEN
        RAISE EXCEPTION 'Give the check-in a title (up to 120 characters).' USING ERRCODE = '22023';
    END IF;
    IF p_starts_at IS NULL OR p_ends_at IS NULL OR p_ends_at <= p_starts_at THEN
        RAISE EXCEPTION 'The end time must be after the start time.' USING ERRCODE = '22023';
    END IF;
    IF p_ends_at - p_starts_at > INTERVAL '7 days' THEN
        RAISE EXCEPTION 'A check-in session can last at most 7 days.' USING ERRCODE = '22023';
    END IF;
    IF p_ends_at <= now() THEN
        RAISE EXCEPTION 'The end time must be in the future.' USING ERRCODE = '22023';
    END IF;
    IF char_length(COALESCE(p_notes, '')) > 1000 THEN
        RAISE EXCEPTION 'The description can be up to 1000 characters.' USING ERRCODE = '22023';
    END IF;

    IF p_member_ids IS NULL THEN
        SELECT COALESCE(array_agg(DISTINCT uba.user_id), ARRAY[]::UUID[]) INTO v_members
        FROM public.user_branch_assignments uba
        WHERE uba.branch_id = p_branch_id AND uba.is_active AND uba.role = 'member';
    ELSE
        SELECT COALESCE(array_agg(DISTINCT m), ARRAY[]::UUID[]) INTO v_members FROM unnest(p_member_ids) m;
        IF EXISTS (SELECT 1 FROM unnest(v_members) m
                   WHERE NOT EXISTS (SELECT 1 FROM public.user_branch_assignments uba
                                     WHERE uba.user_id = m AND uba.branch_id = p_branch_id AND uba.is_active)) THEN
            RAISE EXCEPTION 'Some selected people are not members of this branch.' USING ERRCODE = '22023';
        END IF;
        IF cardinality(v_members) = 0 THEN
            RAISE EXCEPTION 'Choose at least one member.' USING ERRCODE = '22023';
        END IF;
    END IF;

    IF p_session_id IS NULL THEN
        IF p_starts_at < now() - INTERVAL '1 hour' THEN
            RAISE EXCEPTION 'The start time is in the past.' USING ERRCODE = '22023';
        END IF;
        INSERT INTO public.schedule_sessions (branch_id, title, start_time, end_time,
                                              check_in_window_minutes_before, check_in_window_minutes_after,
                                              status, session_kind, notes, created_by, includes_all_members)
        VALUES (p_branch_id, v_title, p_starts_at, p_ends_at, 0, 15, 'scheduled', 'verification',
                NULLIF(trim(COALESCE(p_notes, '')), ''), v_uid, p_member_ids IS NULL)
        RETURNING * INTO v_session;
    ELSE
        SELECT * INTO v_session FROM public.schedule_sessions
        WHERE id = p_session_id AND branch_id = p_branch_id AND session_kind = 'verification' FOR UPDATE;
        IF v_session.id IS NULL THEN
            RAISE EXCEPTION 'Check-in session not found.' USING ERRCODE = 'P0002';
        END IF;
        IF v_session.status = 'cancelled' THEN
            RAISE EXCEPTION 'This check-in session was cancelled and can no longer be changed.' USING ERRCODE = '55000';
        END IF;
        IF v_session.end_time <= now() THEN
            RAISE EXCEPTION 'This check-in session has ended and can no longer be changed.' USING ERRCODE = '55000';
        END IF;
        IF v_session.start_time <= now() AND p_starts_at <> v_session.start_time THEN
            RAISE EXCEPTION 'This check-in session has started; its start time can no longer change.' USING ERRCODE = '55000';
        END IF;
        v_changed := v_session.title <> v_title OR v_session.start_time <> p_starts_at OR v_session.end_time <> p_ends_at;
        SELECT COALESCE(array_agg(a.user_id), ARRAY[]::UUID[]) INTO v_old
        FROM public.check_in_session_people(v_session.id) a;
        UPDATE public.schedule_sessions
        SET title = v_title, start_time = p_starts_at, end_time = p_ends_at,
            notes = NULLIF(trim(COALESCE(p_notes, '')), ''), includes_all_members = p_member_ids IS NULL,
            updated_at = now()
        WHERE id = v_session.id
        RETURNING * INTO v_session;
        -- People taken off the list keep their attendance record if they already checked in.
        DELETE FROM public.session_assignments sa
        WHERE sa.session_id = v_session.id AND NOT (sa.user_id = ANY (v_members));
    END IF;

    INSERT INTO public.session_assignments (session_id, user_id, assignment_type)
    SELECT v_session.id, m, 'verification' FROM unnest(v_members) m
    ON CONFLICT (session_id, user_id) DO NOTHING;

    -- One notification per person per session: later changes update an unread
    -- one instead of adding another (collapse key), and push follows each
    -- person's notification settings (claim_push_notifications).
    v_when := public.branch_time_range_text(p_branch_id, p_starts_at, p_ends_at);
    v_payload := jsonb_build_object('branch_id', p_branch_id, 'session_id', v_session.id, 'route', '/member/check-in');
    PERFORM public.notify_users(
        ARRAY(SELECT m FROM unnest(v_members) m WHERE NOT (m = ANY (v_old))), 'attendance', 'New check-in session',
        v_title || ' · ' || v_when || '. Check in from Kivora while it is open.',
        v_payload, 'check_in:' || v_session.id::text);
    IF v_changed THEN
        PERFORM public.notify_users(
            ARRAY(SELECT m FROM unnest(v_members) m WHERE m = ANY (v_old)), 'attendance', 'Check-in session changed',
            v_title || ' is now ' || v_when || '.',
            v_payload, 'check_in:' || v_session.id::text);
    END IF;
    PERFORM public.notify_users(
        ARRAY(SELECT m FROM unnest(v_old) m WHERE NOT (m = ANY (v_members))), 'attendance', 'Check-in session removed',
        'You are no longer expected to check in for "' || v_title || '".',
        v_payload, 'check_in:' || v_session.id::text);
    RETURN v_session.id;
END;
$$;

CREATE OR REPLACE FUNCTION public.cancel_verification_session(p_session_id UUID, p_reason TEXT DEFAULT NULL)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_session public.schedule_sessions%ROWTYPE;
    v_users UUID[];
    v_reason TEXT := NULLIF(trim(COALESCE(p_reason, '')), '');
BEGIN
    SELECT * INTO v_session FROM public.schedule_sessions
    WHERE id = p_session_id AND session_kind = 'verification' FOR UPDATE;
    IF v_session.id IS NULL THEN
        RAISE EXCEPTION 'Check-in session not found.' USING ERRCODE = 'P0002';
    END IF;
    IF NOT public.has_branch_permission(v_session.branch_id, 'schedules.create_session') THEN
        RAISE EXCEPTION 'You do not have permission to manage check-ins.' USING ERRCODE = '42501';
    END IF;
    IF v_session.status = 'cancelled' THEN RETURN; END IF;
    IF v_session.end_time <= now() THEN
        RAISE EXCEPTION 'This check-in session has already ended.' USING ERRCODE = '55000';
    END IF;
    IF char_length(COALESCE(v_reason, '')) > 300 THEN
        RAISE EXCEPTION 'The reason can be up to 300 characters.' USING ERRCODE = '22023';
    END IF;
    SELECT COALESCE(array_agg(a.user_id), ARRAY[]::UUID[]) INTO v_users
    FROM public.check_in_session_people(p_session_id) a;
    UPDATE public.schedule_sessions
    SET status = 'cancelled', cancel_reason = v_reason, updated_at = now()
    WHERE id = p_session_id;
    PERFORM public.notify_users(
        v_users, 'attendance', 'Check-in session cancelled',
        '"' || v_session.title || '" (' || public.branch_time_range_text(v_session.branch_id, v_session.start_time, v_session.end_time)
            || ') was cancelled.' || COALESCE(' Reason: ' || v_reason, ''),
        jsonb_build_object('branch_id', v_session.branch_id, 'session_id', p_session_id, 'route', '/member/check-in'),
        'check_in:' || p_session_id::text);
END;
$$;

-- ---------------------------------------------------------------------------
-- 5. Admin views: sessions with totals, and who has / has not checked in
-- ---------------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.verification_sessions_overview(UUID);
CREATE FUNCTION public.verification_sessions_overview(p_branch_id UUID)
RETURNS TABLE (session_id UUID, title TEXT, starts_at TIMESTAMPTZ, ends_at TIMESTAMPTZ, status TEXT,
               notes TEXT, includes_all_members BOOLEAN, participants INTEGER, checked_in INTEGER,
               not_checked_in INTEGER, needs_review INTEGER, cancel_reason TEXT, server_now TIMESTAMPTZ)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
BEGIN
    IF NOT public.has_branch_permission(p_branch_id, 'schedules.create_session') THEN
        RAISE EXCEPTION 'You do not have permission to manage check-ins.' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    SELECT s.id, s.title, s.start_time, s.end_time,
           public.check_in_state(s.status, s.start_time, s.end_time),
           s.notes, s.includes_all_members, c.total, c.checked, c.total - c.checked, c.review,
           s.cancel_reason, now()
    FROM public.schedule_sessions s
    CROSS JOIN LATERAL (
        SELECT count(*)::INT AS total,
               count(r.id)::INT AS checked,
               count(r.id) FILTER (WHERE r.overall_verification_status IN ('needs_review', 'failed'))::INT AS review
        FROM public.check_in_session_people(s.id) p
        LEFT JOIN public.attendance_records r
            ON r.session_id = s.id AND r.user_id = p.user_id AND r.check_in_time IS NOT NULL
    ) c
    WHERE s.branch_id = p_branch_id AND s.session_kind = 'verification'
    ORDER BY s.start_time DESC
    LIMIT 300;
END;
$$;

DROP FUNCTION IF EXISTS public.verification_session_participants(UUID);
CREATE FUNCTION public.verification_session_participants(p_session_id UUID)
RETURNS TABLE (user_id UUID, full_name TEXT, avatar_url TEXT, class_name TEXT, member_id TEXT,
               checked_in BOOLEAN, attendance_status TEXT, verification_status TEXT,
               checked_in_at TIMESTAMPTZ, checked_out_at TIMESTAMPTZ)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_branch UUID;
    v_ids BOOLEAN;
BEGIN
    SELECT s.branch_id INTO v_branch FROM public.schedule_sessions s
    WHERE s.id = p_session_id AND s.session_kind = 'verification';
    IF v_branch IS NULL THEN
        RAISE EXCEPTION 'Check-in session not found.' USING ERRCODE = 'P0002';
    END IF;
    IF NOT public.has_branch_permission(v_branch, 'schedules.create_session') THEN
        RAISE EXCEPTION 'You do not have permission to manage check-ins.' USING ERRCODE = '42501';
    END IF;
    v_ids := public.has_branch_permission(v_branch, 'members.view_ids');
    RETURN QUERY
    SELECT p.id, p.full_name, p.avatar_url, p.class_name,
           CASE WHEN v_ids THEN mi.member_id END,
           r.id IS NOT NULL, r.status, r.overall_verification_status, r.check_in_time, r.check_out_time
    FROM public.check_in_session_people(p_session_id) x
    JOIN public.profiles p ON p.id = x.user_id
    LEFT JOIN public.member_ids mi ON mi.user_id = x.user_id
    LEFT JOIN public.attendance_records r
        ON r.session_id = p_session_id AND r.user_id = x.user_id AND r.check_in_time IS NOT NULL
    ORDER BY (r.id IS NULL) DESC, p.full_name;
END;
$$;

-- ---------------------------------------------------------------------------
-- 6. Member view: the signed-in person's check-in sessions in their branch
--    (all that are upcoming or active, and those of the last 30 days)
-- ---------------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.my_verification_sessions();
DROP FUNCTION IF EXISTS public.my_verification_sessions(UUID);
CREATE FUNCTION public.my_verification_sessions(p_branch_id UUID DEFAULT NULL)
RETURNS TABLE (session_id UUID, branch_id UUID, title TEXT, starts_at TIMESTAMPTZ, ends_at TIMESTAMPTZ,
               status TEXT, notes TEXT, attendance_status TEXT, verification_status TEXT,
               checked_in_at TIMESTAMPTZ, checked_out_at TIMESTAMPTZ, cancel_reason TEXT, server_now TIMESTAMPTZ)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
    SELECT s.id, s.branch_id, s.title, s.start_time, s.end_time,
           public.check_in_state(s.status, s.start_time, s.end_time),
           s.notes, r.status, r.overall_verification_status, r.check_in_time, r.check_out_time,
           s.cancel_reason, now()
    FROM public.schedule_sessions s
    LEFT JOIN public.attendance_records r ON r.session_id = s.id AND r.user_id = auth.uid()
    WHERE s.session_kind = 'verification'
      AND (p_branch_id IS NULL OR s.branch_id = p_branch_id)
      AND s.end_time > now() - INTERVAL '30 days'
      -- Only branches the person is an active member of, never another branch.
      AND EXISTS (SELECT 1 FROM public.user_branch_assignments uba
                  WHERE uba.user_id = auth.uid() AND uba.branch_id = s.branch_id AND uba.is_active)
      AND (r.id IS NOT NULL OR public.check_in_session_is_for(s.id, auth.uid()))
    ORDER BY s.start_time
    LIMIT 300;
$$;

REVOKE ALL ON FUNCTION public.save_verification_session(UUID, TEXT, TIMESTAMPTZ, TIMESTAMPTZ, UUID[], TEXT, UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.cancel_verification_session(UUID, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.verification_sessions_overview(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.verification_session_participants(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.my_verification_sessions(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.save_verification_session(UUID, TEXT, TIMESTAMPTZ, TIMESTAMPTZ, UUID[], TEXT, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.cancel_verification_session(UUID, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.verification_sessions_overview(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.verification_session_participants(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.my_verification_sessions(UUID) TO authenticated;

-- ---------------------------------------------------------------------------
-- 7. Check-in and check-out. A check-in names its session; the database
--    decides whether it is open. No session is ever created here.
-- ---------------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.record_attendance(TEXT, UUID, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION,
                                                 BOOLEAN, JSONB, TEXT, TEXT);
DROP FUNCTION IF EXISTS public.record_attendance(TEXT, UUID, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION,
                                                 BOOLEAN, JSONB, TEXT, TEXT, UUID);
CREATE FUNCTION public.record_attendance(
    p_action TEXT,
    p_branch_id UUID DEFAULT NULL,
    p_latitude DOUBLE PRECISION DEFAULT NULL,
    p_longitude DOUBLE PRECISION DEFAULT NULL,
    p_accuracy_meters DOUBLE PRECISION DEFAULT NULL,
    p_biometric_verified BOOLEAN DEFAULT NULL,
    p_client_metadata JSONB DEFAULT '{}'::jsonb,
    p_wifi_ssid TEXT DEFAULT NULL,
    p_wifi_bssid TEXT DEFAULT NULL,
    p_session_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_now TIMESTAMPTZ := now();
    v_branch public.branches%ROWTYPE;
    v_session public.schedule_sessions%ROWTYPE;
    v_record public.attendance_records%ROWTYPE;
    v_distance DOUBLE PRECISION;
    v_gps TEXT := 'unavailable';
    v_bio TEXT := 'unavailable';
    v_net TEXT := 'unavailable';
    v_overall TEXT;
    v_status TEXT;
    v_message TEXT;
    v_meta JSONB := COALESCE(p_client_metadata, '{}'::jsonb);
    v_ssid TEXT := NULLIF(trim(COALESCE(p_wifi_ssid, '')), '');
    v_bssid TEXT := lower(NULLIF(trim(COALESCE(p_wifi_bssid, '')), ''));
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'You must be signed in to check in.' USING ERRCODE = '42501';
    END IF;
    IF p_action NOT IN ('check_in', 'check_out') THEN
        RAISE EXCEPTION 'Action must be check_in or check_out.' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT 1 FROM public.profiles WHERE id = v_uid AND account_status IN ('suspended', 'deactivated')) THEN
        RAISE EXCEPTION 'Your account is not active. Contact your branch admin.' USING ERRCODE = '42501';
    END IF;

    IF p_action = 'check_in' THEN
        IF p_session_id IS NULL THEN
            RAISE EXCEPTION 'Choose a check-in session. You can only check in while a session published by your branch admin is open.'
                USING ERRCODE = '22023';
        END IF;
        -- FOR SHARE: a cancel or edit of this session waits until this check-in is done.
        SELECT * INTO v_session FROM public.schedule_sessions
        WHERE id = p_session_id AND session_kind = 'verification' FOR SHARE;
        IF v_session.id IS NULL OR (p_branch_id IS NOT NULL AND v_session.branch_id <> p_branch_id) THEN
            RAISE EXCEPTION 'Check-in session not found.' USING ERRCODE = 'P0002';
        END IF;
        IF NOT public.is_branch_member(v_session.branch_id) THEN
            RAISE EXCEPTION 'You are not an active member of this branch.' USING ERRCODE = '42501';
        END IF;
        IF v_session.status = 'cancelled' THEN
            RAISE EXCEPTION 'This check-in session was cancelled.' USING ERRCODE = '55000';
        END IF;
        IF v_now < v_session.start_time THEN
            RAISE EXCEPTION 'This check-in session has not started yet.' USING ERRCODE = '55000';
        END IF;
        IF v_now >= v_session.end_time THEN
            RAISE EXCEPTION 'This check-in session has ended.' USING ERRCODE = '55000';
        END IF;
        IF NOT public.check_in_session_is_for(v_session.id, v_uid) THEN
            RAISE EXCEPTION 'This check-in session is not for you.' USING ERRCODE = '42501';
        END IF;
        SELECT * INTO v_branch FROM public.branches WHERE id = v_session.branch_id;

        SELECT * INTO v_record FROM public.attendance_records
        WHERE session_id = v_session.id AND user_id = v_uid;
        IF v_record.id IS NOT NULL THEN
            RETURN jsonb_build_object(
                'success', TRUE, 'already_recorded', TRUE, 'action', p_action,
                'record_id', v_record.id, 'session_id', v_session.id, 'status', v_record.status,
                'overall', v_record.overall_verification_status,
                'check_in_time', v_record.check_in_time, 'check_out_time', v_record.check_out_time,
                'session_title', v_session.title, 'branch_name', v_branch.name,
                'message', 'You have already checked in for ' || v_session.title || '.'
            );
        END IF;
    ELSE
        IF p_session_id IS NOT NULL THEN
            SELECT * INTO v_record FROM public.attendance_records
            WHERE session_id = p_session_id AND user_id = v_uid
              AND check_in_time IS NOT NULL AND check_out_time IS NULL;
        ELSE
            SELECT ar.* INTO v_record FROM public.attendance_records ar
            WHERE ar.user_id = v_uid AND (p_branch_id IS NULL OR ar.branch_id = p_branch_id)
              AND ar.check_in_time IS NOT NULL AND ar.check_out_time IS NULL
              AND ar.check_in_time > v_now - INTERVAL '24 hours'
            ORDER BY ar.check_in_time DESC LIMIT 1;
        END IF;
        IF v_record.id IS NULL THEN
            RAISE EXCEPTION 'No open check-in found to check out from.' USING ERRCODE = 'P0002';
        END IF;
        IF NOT public.is_branch_member(v_record.branch_id) THEN
            RAISE EXCEPTION 'You are not an active member of this branch.' USING ERRCODE = '42501';
        END IF;
        SELECT * INTO v_branch FROM public.branches WHERE id = v_record.branch_id;
        SELECT * INTO v_session FROM public.schedule_sessions WHERE id = v_record.session_id;
    END IF;

    -- Fingerprint (the device reports the result; enabled methods only).
    IF v_branch.verify_fingerprint THEN
        v_bio := CASE WHEN p_biometric_verified IS TRUE THEN 'passed' ELSE 'failed' END;
    END IF;

    -- Location
    IF v_branch.verify_location THEN
        IF v_branch.latitude IS NULL OR v_branch.longitude IS NULL THEN
            v_gps := 'failed';
            v_message := 'Your branch location has not been set up yet. Ask your branch admin.';
        ELSIF p_latitude IS NULL OR p_longitude IS NULL THEN
            v_gps := 'failed';
            v_message := 'Your location is needed to check in. Turn on location and try again.';
        ELSE
            IF p_latitude NOT BETWEEN -90 AND 90 OR p_longitude NOT BETWEEN -180 AND 180 THEN
                RAISE EXCEPTION 'Invalid coordinates.' USING ERRCODE = '22023';
            END IF;
            v_distance := public.haversine_meters(p_latitude, p_longitude, v_branch.latitude, v_branch.longitude);
            IF v_distance <= LEAST(v_branch.geofence_radius_meters, 10000) THEN
                v_gps := 'passed';
            ELSIF COALESCE(p_accuracy_meters, 0) > 50
                  AND v_distance - p_accuracy_meters <= LEAST(v_branch.geofence_radius_meters, 10000) THEN
                v_gps := 'needs_review';
            ELSE
                v_gps := 'failed';
                v_message := 'You appear to be outside the branch area.';
            END IF;
        END IF;
    END IF;

    -- Wi-Fi: an approved entry matches by BSSID when it lists one, else by SSID.
    IF v_branch.verify_wifi THEN
        IF jsonb_array_length(v_branch.approved_wifi) = 0 THEN
            v_net := 'failed';
            v_message := COALESCE(v_message, 'No approved Wi-Fi networks are set up for this branch.');
        ELSIF v_ssid IS NULL AND v_bssid IS NULL THEN
            v_net := 'failed';
            v_message := COALESCE(v_message, 'Connect to your branch Wi-Fi to check in.');
        ELSIF EXISTS (
            SELECT 1 FROM jsonb_array_elements(v_branch.approved_wifi) w
            WHERE (NULLIF(w->>'bssid', '') IS NOT NULL AND lower(w->>'bssid') = v_bssid)
               OR (NULLIF(w->>'bssid', '') IS NULL AND v_ssid IS NOT NULL AND w->>'ssid' = v_ssid)
        ) THEN
            v_net := 'passed';
        ELSE
            v_net := 'failed';
            v_message := COALESCE(v_message, 'You are not connected to an approved branch Wi-Fi network.');
        END IF;
    END IF;

    IF v_bio = 'failed' THEN
        v_message := COALESCE(v_message, 'Fingerprint verification is required to check in.');
    END IF;

    v_overall := CASE
        WHEN 'failed' IN (v_gps, v_bio, v_net) THEN 'failed'
        WHEN 'needs_review' IN (v_gps, v_bio, v_net) THEN 'needs_review'
        WHEN 'passed' IN (v_gps, v_bio, v_net) THEN 'passed'
        ELSE 'needs_review' -- no method enabled: an admin reviews it, never auto-approved
    END;

    IF v_overall = 'failed' THEN
        INSERT INTO public.verification_logs (attendance_record_id, user_id, verification_factor, result,
                                              evidence_summary, failure_reason)
        SELECT NULL, v_uid, f.factor, f.result, f.evidence, f.reason
        FROM (VALUES
            ('gps', v_gps, v_branch.verify_location,
             jsonb_build_object('branch_id', v_branch.id, 'session_id', v_session.id, 'action', p_action,
                                'distance_m', round(v_distance::NUMERIC, 1),
                                'accuracy_m', p_accuracy_meters, 'radius_m', v_branch.geofence_radius_meters),
             CASE WHEN v_gps = 'failed' THEN 'Outside branch geofence or location unavailable' END),
            ('biometric', v_bio, v_branch.verify_fingerprint,
             jsonb_build_object('branch_id', v_branch.id, 'session_id', v_session.id, 'action', p_action),
             CASE WHEN v_bio = 'failed' THEN 'Fingerprint not verified on device' END),
            ('network', v_net, v_branch.verify_wifi,
             jsonb_build_object('branch_id', v_branch.id, 'session_id', v_session.id, 'action', p_action, 'ssid', v_ssid),
             CASE WHEN v_net = 'failed' THEN 'Not on an approved Wi-Fi network' END)
        ) AS f(factor, result, enabled, evidence, reason)
        WHERE f.enabled;
        RETURN jsonb_build_object(
            'success', FALSE, 'action', p_action, 'overall', v_overall, 'session_id', v_session.id,
            'gps', v_gps, 'biometric', v_bio, 'wifi', v_net, 'distance_m', round(v_distance::NUMERIC, 1),
            'radius_m', v_branch.geofence_radius_meters, 'branch_name', v_branch.name,
            'session_title', v_session.title,
            'message', COALESCE(v_message, 'Verification failed.')
        );
    END IF;

    IF p_action = 'check_in' THEN
        v_status := CASE
            WHEN v_overall = 'needs_review' THEN 'needs_review'
            WHEN v_now > v_session.start_time + make_interval(mins => v_session.check_in_window_minutes_after) THEN 'late'
            ELSE 'present'
        END;
        -- Atomic: the unique (session_id, user_id) key turns a second, parallel
        -- check-in into "already checked in".
        INSERT INTO public.attendance_records (branch_id, session_id, user_id, check_in_time, status,
                                               overall_verification_status)
        VALUES (v_branch.id, v_session.id, v_uid, v_now, v_status, v_overall)
        ON CONFLICT (session_id, user_id) DO NOTHING
        RETURNING * INTO v_record;
        IF v_record.id IS NULL THEN
            SELECT * INTO v_record FROM public.attendance_records WHERE session_id = v_session.id AND user_id = v_uid;
            RETURN jsonb_build_object(
                'success', TRUE, 'already_recorded', TRUE, 'action', p_action,
                'record_id', v_record.id, 'session_id', v_session.id, 'status', v_record.status,
                'overall', v_record.overall_verification_status,
                'check_in_time', v_record.check_in_time, 'check_out_time', v_record.check_out_time,
                'session_title', v_session.title, 'branch_name', v_branch.name,
                'message', 'You have already checked in for ' || v_session.title || '.'
            );
        END IF;
        v_message := 'You have successfully checked in for ' || v_session.title || '.';
    ELSE
        UPDATE public.attendance_records
        SET check_out_time = v_now,
            duration_seconds = EXTRACT(EPOCH FROM (v_now - v_record.check_in_time))::INT
        WHERE id = v_record.id
        RETURNING * INTO v_record;
        v_message := 'You have checked out of ' || COALESCE(v_session.title, 'your session') || '.';
    END IF;

    INSERT INTO public.attendance_events (attendance_record_id, event_type, event_timestamp, client_metadata)
    VALUES (v_record.id, CASE p_action WHEN 'check_in' THEN 'check_in_confirmed' ELSE 'check_out_confirmed' END,
            v_now, v_meta || jsonb_build_object('gps', v_gps, 'biometric', v_bio, 'wifi', v_net));

    INSERT INTO public.verification_logs (attendance_record_id, user_id, verification_factor, result, evidence_summary)
    SELECT v_record.id, v_uid, f.factor, f.result, f.evidence
    FROM (VALUES
        ('gps', v_gps, v_branch.verify_location,
         jsonb_build_object('action', p_action, 'distance_m', round(v_distance::NUMERIC, 1),
                            'accuracy_m', p_accuracy_meters, 'radius_m', v_branch.geofence_radius_meters)),
        ('biometric', v_bio, v_branch.verify_fingerprint, jsonb_build_object('action', p_action)),
        ('network', v_net, v_branch.verify_wifi, jsonb_build_object('action', p_action, 'ssid', v_ssid))
    ) AS f(factor, result, enabled, evidence)
    WHERE f.enabled;

    RETURN jsonb_build_object(
        'success', TRUE, 'already_recorded', FALSE, 'action', p_action,
        'record_id', v_record.id, 'session_id', v_session.id, 'status', v_record.status, 'overall', v_overall,
        'gps', v_gps, 'biometric', v_bio, 'wifi', v_net, 'distance_m', round(v_distance::NUMERIC, 1),
        'radius_m', v_branch.geofence_radius_meters,
        'check_in_time', v_record.check_in_time, 'check_out_time', v_record.check_out_time,
        'duration_seconds', v_record.duration_seconds,
        'session_title', v_session.title, 'branch_name', v_branch.name,
        'message', v_message
    );
END;
$$;
REVOKE ALL ON FUNCTION public.record_attendance(TEXT, UUID, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION,
                                                BOOLEAN, JSONB, TEXT, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_attendance(TEXT, UUID, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION,
                                                  BOOLEAN, JSONB, TEXT, TEXT, UUID) TO authenticated;

-- Ask PostgREST to pick up the changed functions.
NOTIFY pgrst, 'reload schema';
