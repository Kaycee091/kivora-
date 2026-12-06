-- 00022  Recurring check-in schedules, admin hand-over, leaving rules
--
-- Needs 00021. Safe to run more than once. Deletes nothing but future,
-- not-yet-started check-in sessions that a recurring schedule generated and
-- nobody has checked in to (when that schedule is edited, paused or
-- cancelled), so they can be generated again with the new times.
--
-- A recurring schedule says which days (ISO 1 = Monday ... 7 = Sunday), every
-- how many weeks, and at which times (one or more start/end slots, in the
-- schedule's time zone) check-in sessions happen. Sessions are generated for
-- the next 7 days as ordinary check-in sessions (schedule_sessions, kind
-- 'verification', schedule_id set), so everything from 00021 applies to them
-- unchanged: server time, start <= now < end, branch isolation, one check-in
-- per person, the verification methods of the branch.

-- ---------------------------------------------------------------------------
-- 1. Schedules
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.check_in_schedules (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    branch_id UUID NOT NULL REFERENCES public.branches(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    notes TEXT,
    timezone TEXT NOT NULL DEFAULT 'UTC',
    days_of_week SMALLINT[] NOT NULL,
    week_interval SMALLINT NOT NULL DEFAULT 1,
    slots JSONB NOT NULL,
    starts_on DATE NOT NULL,
    ends_on DATE,
    member_ids UUID[],
    status TEXT NOT NULL DEFAULT 'active',
    created_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    generated_at TIMESTAMPTZ,
    CONSTRAINT check_in_schedules_title CHECK (char_length(trim(title)) BETWEEN 1 AND 120),
    CONSTRAINT check_in_schedules_notes CHECK (notes IS NULL OR char_length(notes) <= 1000),
    CONSTRAINT check_in_schedules_days CHECK (cardinality(days_of_week) BETWEEN 1 AND 7
                                              AND days_of_week <@ ARRAY[1, 2, 3, 4, 5, 6, 7]::SMALLINT[]),
    CONSTRAINT check_in_schedules_interval CHECK (week_interval BETWEEN 1 AND 4),
    CONSTRAINT check_in_schedules_dates CHECK (ends_on IS NULL OR ends_on >= starts_on),
    CONSTRAINT check_in_schedules_status CHECK (status IN ('active', 'paused', 'cancelled')),
    CONSTRAINT check_in_schedules_slots CHECK (jsonb_typeof(slots) = 'array'
                                               AND jsonb_array_length(slots) BETWEEN 1 AND 12)
);
CREATE INDEX IF NOT EXISTS idx_check_in_schedules_branch ON public.check_in_schedules (branch_id, status);

ALTER TABLE public.schedule_sessions
    ADD COLUMN IF NOT EXISTS schedule_id UUID REFERENCES public.check_in_schedules(id) ON DELETE SET NULL;
CREATE UNIQUE INDEX IF NOT EXISTS uq_schedule_sessions_occurrence
    ON public.schedule_sessions (schedule_id, start_time) WHERE schedule_id IS NOT NULL;

-- Read by the people who manage check-ins in that branch; written only
-- through the functions below.
ALTER TABLE public.check_in_schedules ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS check_in_schedules_select ON public.check_in_schedules;
CREATE POLICY check_in_schedules_select ON public.check_in_schedules FOR SELECT TO authenticated
    USING (public.has_branch_permission(branch_id, 'schedules.create_session'));
REVOKE ALL ON public.check_in_schedules FROM anon;
REVOKE INSERT, UPDATE, DELETE ON public.check_in_schedules FROM authenticated;
GRANT SELECT ON public.check_in_schedules TO authenticated;
GRANT ALL ON public.check_in_schedules TO service_role;

-- Cancelled schedules stay cancelled.
CREATE OR REPLACE FUNCTION public.check_check_in_schedule_update()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
    IF NEW.branch_id <> OLD.branch_id THEN
        RAISE EXCEPTION 'A schedule cannot be moved to another branch.' USING ERRCODE = '42501';
    END IF;
    IF OLD.status = 'cancelled' AND NEW IS DISTINCT FROM OLD THEN
        RAISE EXCEPTION 'This schedule was cancelled and can no longer be changed.' USING ERRCODE = '55000';
    END IF;
    RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_check_in_schedule_integrity ON public.check_in_schedules;
CREATE TRIGGER trg_check_in_schedule_integrity
    BEFORE UPDATE ON public.check_in_schedules
    FOR EACH ROW EXECUTE FUNCTION public.check_check_in_schedule_update();

-- Branch time zone, for defaults and the time zone list.
CREATE OR REPLACE FUNCTION public.is_valid_timezone(p_tz TEXT)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SET search_path = public, pg_temp
AS $$
    SELECT p_tz IS NOT NULL AND EXISTS (SELECT 1 FROM pg_timezone_names WHERE name = p_tz);
$$;
GRANT EXECUTE ON FUNCTION public.is_valid_timezone(TEXT) TO authenticated;

-- "Mon, Wed · 08:00–09:00, 17:00–18:00 (Africa/Lagos)"
CREATE OR REPLACE FUNCTION public.check_in_schedule_text(s public.check_in_schedules)
RETURNS TEXT
LANGUAGE sql
STABLE
SET search_path = public, pg_temp
AS $$
    SELECT CASE WHEN cardinality(s.days_of_week) = 7 THEN 'Every day'
                ELSE (SELECT string_agg((ARRAY['Mon','Tue','Wed','Thu','Fri','Sat','Sun'])[d], ', ' ORDER BY d)
                      FROM unnest(s.days_of_week) d) END
        || CASE WHEN s.week_interval > 1 THEN ' (every ' || s.week_interval || ' weeks)' ELSE '' END
        || ' · '
        || (SELECT string_agg((x->>'start') || '–' || (x->>'end'), ', ' ORDER BY x->>'start')
            FROM jsonb_array_elements(s.slots) x)
        || ' (' || s.timezone || ')';
$$;

-- Creates the sessions of the next 7 days (branch-local dates) that are not
-- over yet. Existing ones are left alone (unique schedule_id + start_time).
CREATE OR REPLACE FUNCTION public.generate_check_in_sessions(p_schedule_id UUID)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    s public.check_in_schedules%ROWTYPE;
    v_today DATE;
    d DATE;
    slot JSONB;
    v_start TIMESTAMPTZ;
    v_end TIMESTAMPTZ;
    v_id UUID;
    v_made INTEGER := 0;
BEGIN
    SELECT * INTO s FROM public.check_in_schedules WHERE id = p_schedule_id FOR UPDATE;
    IF s.id IS NULL OR s.status <> 'active' THEN RETURN 0; END IF;
    v_today := (now() AT TIME ZONE s.timezone)::date;
    FOR d IN
        SELECT g::date FROM generate_series(GREATEST(v_today, s.starts_on),
                                            LEAST(v_today + 7, COALESCE(s.ends_on, v_today + 7)),
                                            INTERVAL '1 day') g
    LOOP
        CONTINUE WHEN NOT (extract(isodow FROM d)::SMALLINT = ANY (s.days_of_week));
        -- Every n weeks, counted from the week the schedule starts in.
        CONTINUE WHEN ((date_trunc('week', d)::date - date_trunc('week', s.starts_on)::date) / 7) % s.week_interval <> 0;
        FOR slot IN SELECT * FROM jsonb_array_elements(s.slots) LOOP
            v_start := (d + (slot->>'start')::time) AT TIME ZONE s.timezone;
            v_end := (d + (slot->>'end')::time) AT TIME ZONE s.timezone;
            CONTINUE WHEN v_end <= now();
            v_id := NULL;
            INSERT INTO public.schedule_sessions (branch_id, title, start_time, end_time,
                                                  check_in_window_minutes_before, check_in_window_minutes_after,
                                                  status, session_kind, notes, created_by, includes_all_members,
                                                  schedule_id)
            VALUES (s.branch_id, s.title, v_start, v_end, 0, 15, 'scheduled', 'verification', s.notes,
                    s.created_by, s.member_ids IS NULL, s.id)
            ON CONFLICT (schedule_id, start_time) WHERE schedule_id IS NOT NULL DO NOTHING
            RETURNING id INTO v_id;
            IF v_id IS NOT NULL THEN
                v_made := v_made + 1;
                INSERT INTO public.session_assignments (session_id, user_id, assignment_type)
                SELECT v_id, m, 'verification'
                FROM unnest(COALESCE(s.member_ids, ARRAY(
                    SELECT uba.user_id FROM public.user_branch_assignments uba
                    WHERE uba.branch_id = s.branch_id AND uba.is_active AND uba.role = 'member'))) m
                WHERE EXISTS (SELECT 1 FROM public.user_branch_assignments uba
                              WHERE uba.user_id = m AND uba.branch_id = s.branch_id AND uba.is_active)
                ON CONFLICT (session_id, user_id) DO NOTHING;
            END IF;
        END LOOP;
    END LOOP;
    UPDATE public.check_in_schedules SET generated_at = now() WHERE id = s.id;
    RETURN v_made;
END;
$$;
REVOKE ALL ON FUNCTION public.generate_check_in_sessions(UUID) FROM PUBLIC, anon, authenticated;

-- Keeps the next days generated. Called whenever someone opens a check-in
-- list; does real work at most every 10 minutes per schedule.
CREATE OR REPLACE FUNCTION public.refresh_check_in_schedules(p_branch_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE r RECORD;
BEGIN
    FOR r IN SELECT id FROM public.check_in_schedules
             WHERE branch_id = p_branch_id AND status = 'active'
               AND (generated_at IS NULL OR generated_at < now() - INTERVAL '10 minutes')
    LOOP
        PERFORM public.generate_check_in_sessions(r.id);
    END LOOP;
END;
$$;
REVOKE ALL ON FUNCTION public.refresh_check_in_schedules(UUID) FROM PUBLIC, anon, authenticated;

-- Removes the schedule's future sessions that have not started and have no
-- check-ins, so new times can be generated. Returns how many were removed.
CREATE OR REPLACE FUNCTION public.clear_future_check_in_sessions(p_schedule_id UUID)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE v_n INTEGER;
BEGIN
    DELETE FROM public.schedule_sessions ss
    WHERE ss.schedule_id = p_schedule_id AND ss.start_time > now()
      AND NOT EXISTS (SELECT 1 FROM public.attendance_records r WHERE r.session_id = ss.id);
    GET DIAGNOSTICS v_n = ROW_COUNT;
    RETURN v_n;
END;
$$;
REVOKE ALL ON FUNCTION public.clear_future_check_in_sessions(UUID) FROM PUBLIC, anon, authenticated;

-- People a schedule is for (chosen members, or every active member).
CREATE OR REPLACE FUNCTION public.check_in_schedule_people(s public.check_in_schedules)
RETURNS UUID[]
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
    SELECT COALESCE(array_agg(DISTINCT uba.user_id), ARRAY[]::UUID[])
    FROM public.user_branch_assignments uba
    WHERE uba.branch_id = s.branch_id AND uba.is_active
      AND (CASE WHEN s.member_ids IS NULL THEN uba.role = 'member' ELSE uba.user_id = ANY (s.member_ids) END);
$$;
REVOKE ALL ON FUNCTION public.check_in_schedule_people(public.check_in_schedules) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. Create / edit, pause / resume / cancel (admins, or roles an admin gave
--    "schedules.create_session")
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.save_check_in_schedule(
    p_branch_id UUID,
    p_title TEXT,
    p_days SMALLINT[],
    p_slots JSONB,
    p_starts_on DATE,
    p_ends_on DATE DEFAULT NULL,
    p_timezone TEXT DEFAULT NULL,
    p_week_interval INTEGER DEFAULT 1,
    p_member_ids UUID[] DEFAULT NULL,
    p_notes TEXT DEFAULT NULL,
    p_schedule_id UUID DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_title TEXT := trim(COALESCE(p_title, ''));
    v_tz TEXT;
    v_days SMALLINT[];
    v_slots JSONB;
    v_members UUID[];
    s public.check_in_schedules%ROWTYPE;
    v_new BOOLEAN := p_schedule_id IS NULL;
BEGIN
    IF v_uid IS NULL OR NOT public.has_branch_permission(p_branch_id, 'schedules.create_session') THEN
        RAISE EXCEPTION 'You do not have permission to manage check-ins.' USING ERRCODE = '42501';
    END IF;
    IF char_length(v_title) NOT BETWEEN 1 AND 120 THEN
        RAISE EXCEPTION 'Give the check-in a title (up to 120 characters).' USING ERRCODE = '22023';
    END IF;
    IF char_length(COALESCE(p_notes, '')) > 1000 THEN
        RAISE EXCEPTION 'The description can be up to 1000 characters.' USING ERRCODE = '22023';
    END IF;
    SELECT COALESCE(array_agg(DISTINCT d ORDER BY d), ARRAY[]::SMALLINT[]) INTO v_days FROM unnest(p_days) d;
    IF cardinality(v_days) = 0 OR NOT (v_days <@ ARRAY[1, 2, 3, 4, 5, 6, 7]::SMALLINT[]) THEN
        RAISE EXCEPTION 'Choose at least one day of the week.' USING ERRCODE = '22023';
    END IF;
    IF p_week_interval IS NULL OR p_week_interval NOT BETWEEN 1 AND 4 THEN
        RAISE EXCEPTION 'A schedule repeats every 1 to 4 weeks.' USING ERRCODE = '22023';
    END IF;
    IF p_starts_on IS NULL THEN
        RAISE EXCEPTION 'Choose the first date.' USING ERRCODE = '22023';
    END IF;
    IF p_ends_on IS NOT NULL AND p_ends_on < p_starts_on THEN
        RAISE EXCEPTION 'The last date must not be before the first date.' USING ERRCODE = '22023';
    END IF;
    SELECT COALESCE(NULLIF(trim(p_timezone), ''), b.timezone, 'UTC') INTO v_tz FROM public.branches b WHERE b.id = p_branch_id;
    IF NOT public.is_valid_timezone(v_tz) THEN
        RAISE EXCEPTION 'Unknown time zone.' USING ERRCODE = '22023';
    END IF;

    -- Slots: "HH:MM" start and end, end after start, no overlaps, at most 12.
    IF p_slots IS NULL OR jsonb_typeof(p_slots) <> 'array' OR jsonb_array_length(p_slots) NOT BETWEEN 1 AND 12 THEN
        RAISE EXCEPTION 'Add between 1 and 12 check-in times.' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_slots) x
               WHERE COALESCE(x->>'start', '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
                  OR COALESCE(x->>'end', '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$') THEN
        RAISE EXCEPTION 'Times must look like 08:30.' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_slots) x WHERE (x->>'end')::time <= (x->>'start')::time) THEN
        RAISE EXCEPTION 'Each end time must be after its start time.' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_slots) WITH ORDINALITY a(x, i)
               JOIN jsonb_array_elements(p_slots) WITH ORDINALITY b(y, j) ON a.i < b.j
               WHERE (a.x->>'start')::time < (b.y->>'end')::time AND (b.y->>'start')::time < (a.x->>'end')::time) THEN
        RAISE EXCEPTION 'Check-in times must not overlap.' USING ERRCODE = '22023';
    END IF;
    SELECT jsonb_agg(jsonb_build_object('start', x->>'start', 'end', x->>'end') ORDER BY x->>'start')
    INTO v_slots FROM jsonb_array_elements(p_slots) x;

    IF p_member_ids IS NOT NULL THEN
        SELECT COALESCE(array_agg(DISTINCT m), ARRAY[]::UUID[]) INTO v_members FROM unnest(p_member_ids) m;
        IF cardinality(v_members) = 0 THEN
            RAISE EXCEPTION 'Choose at least one member.' USING ERRCODE = '22023';
        END IF;
        IF EXISTS (SELECT 1 FROM unnest(v_members) m
                   WHERE NOT EXISTS (SELECT 1 FROM public.user_branch_assignments uba
                                     WHERE uba.user_id = m AND uba.branch_id = p_branch_id AND uba.is_active)) THEN
            RAISE EXCEPTION 'Some selected people are not members of this branch.' USING ERRCODE = '22023';
        END IF;
    END IF;

    IF v_new THEN
        IF p_starts_on < (now() AT TIME ZONE v_tz)::date THEN
            RAISE EXCEPTION 'The first date is in the past.' USING ERRCODE = '22023';
        END IF;
        INSERT INTO public.check_in_schedules (branch_id, title, notes, timezone, days_of_week, week_interval, slots,
                                               starts_on, ends_on, member_ids, created_by)
        VALUES (p_branch_id, v_title, NULLIF(trim(COALESCE(p_notes, '')), ''), v_tz, v_days, p_week_interval, v_slots,
                p_starts_on, p_ends_on, v_members, v_uid)
        RETURNING * INTO s;
    ELSE
        SELECT * INTO s FROM public.check_in_schedules
        WHERE id = p_schedule_id AND branch_id = p_branch_id FOR UPDATE;
        IF s.id IS NULL THEN
            RAISE EXCEPTION 'Schedule not found.' USING ERRCODE = 'P0002';
        END IF;
        IF s.status = 'cancelled' THEN
            RAISE EXCEPTION 'This schedule was cancelled and can no longer be changed.' USING ERRCODE = '55000';
        END IF;
        UPDATE public.check_in_schedules
        SET title = v_title, notes = NULLIF(trim(COALESCE(p_notes, '')), ''), timezone = v_tz, days_of_week = v_days,
            week_interval = p_week_interval, slots = v_slots, starts_on = p_starts_on, ends_on = p_ends_on,
            member_ids = v_members, updated_at = now(), generated_at = NULL
        WHERE id = s.id
        RETURNING * INTO s;
        -- Sessions already running or finished keep their times (00021 rules).
        PERFORM public.clear_future_check_in_sessions(s.id);
    END IF;
    PERFORM public.generate_check_in_sessions(s.id);

    PERFORM public.notify_users(
        public.check_in_schedule_people(s), 'attendance',
        CASE WHEN v_new THEN 'New check-in schedule' ELSE 'Check-in schedule changed' END,
        s.title || ' · ' || public.check_in_schedule_text(s) || '. Check in from Kivora while a session is open.',
        jsonb_build_object('branch_id', s.branch_id, 'schedule_id', s.id, 'route', '/member/check-in'),
        'check_in_schedule:' || s.id::text);
    RETURN s.id;
END;
$$;

CREATE OR REPLACE FUNCTION public.set_check_in_schedule_status(p_schedule_id UUID, p_status TEXT)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE s public.check_in_schedules%ROWTYPE;
BEGIN
    IF p_status NOT IN ('active', 'paused', 'cancelled') THEN
        RAISE EXCEPTION 'Status must be active, paused or cancelled.' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO s FROM public.check_in_schedules WHERE id = p_schedule_id FOR UPDATE;
    IF s.id IS NULL THEN
        RAISE EXCEPTION 'Schedule not found.' USING ERRCODE = 'P0002';
    END IF;
    IF NOT public.has_branch_permission(s.branch_id, 'schedules.create_session') THEN
        RAISE EXCEPTION 'You do not have permission to manage check-ins.' USING ERRCODE = '42501';
    END IF;
    IF s.status = p_status THEN RETURN; END IF;
    IF s.status = 'cancelled' THEN
        RAISE EXCEPTION 'This schedule was cancelled and can no longer be changed.' USING ERRCODE = '55000';
    END IF;
    UPDATE public.check_in_schedules SET status = p_status, updated_at = now(), generated_at = NULL
    WHERE id = s.id RETURNING * INTO s;
    IF p_status = 'active' THEN
        PERFORM public.generate_check_in_sessions(s.id);
    ELSE
        PERFORM public.clear_future_check_in_sessions(s.id);
    END IF;
    PERFORM public.notify_users(
        public.check_in_schedule_people(s), 'attendance',
        CASE p_status WHEN 'active' THEN 'Check-in schedule resumed'
                      WHEN 'paused' THEN 'Check-in schedule paused'
                      ELSE 'Check-in schedule cancelled' END,
        s.title || ' · ' || public.check_in_schedule_text(s) || '.',
        jsonb_build_object('branch_id', s.branch_id, 'schedule_id', s.id, 'route', '/member/check-in'),
        'check_in_schedule:' || s.id::text);
END;
$$;

-- Schedules of a branch with their next session.
CREATE OR REPLACE FUNCTION public.check_in_schedules_overview(p_branch_id UUID)
RETURNS TABLE (schedule_id UUID, title TEXT, notes TEXT, timezone TEXT, days_of_week SMALLINT[],
               week_interval SMALLINT, slots JSONB, starts_on DATE, ends_on DATE, member_ids UUID[],
               status TEXT, summary TEXT, next_start TIMESTAMPTZ, next_end TIMESTAMPTZ)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
BEGIN
    IF NOT public.has_branch_permission(p_branch_id, 'schedules.create_session') THEN
        RAISE EXCEPTION 'You do not have permission to manage check-ins.' USING ERRCODE = '42501';
    END IF;
    PERFORM public.refresh_check_in_schedules(p_branch_id);
    RETURN QUERY
    SELECT s.id, s.title, s.notes, s.timezone, s.days_of_week, s.week_interval, s.slots, s.starts_on, s.ends_on,
           s.member_ids, s.status, public.check_in_schedule_text(s), n.start_time, n.end_time
    FROM public.check_in_schedules s
    LEFT JOIN LATERAL (
        SELECT ss.start_time, ss.end_time FROM public.schedule_sessions ss
        WHERE ss.schedule_id = s.id AND ss.end_time > now() AND ss.status <> 'cancelled'
        ORDER BY ss.start_time LIMIT 1
    ) n ON TRUE
    WHERE s.branch_id = p_branch_id
    ORDER BY (s.status = 'cancelled'), s.created_at DESC;
END;
$$;

REVOKE ALL ON FUNCTION public.save_check_in_schedule(UUID, TEXT, SMALLINT[], JSONB, DATE, DATE, TEXT, INTEGER, UUID[], TEXT, UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.set_check_in_schedule_status(UUID, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.check_in_schedules_overview(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.save_check_in_schedule(UUID, TEXT, SMALLINT[], JSONB, DATE, DATE, TEXT, INTEGER, UUID[], TEXT, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.set_check_in_schedule_status(UUID, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.check_in_schedules_overview(UUID) TO authenticated;

-- ---------------------------------------------------------------------------
-- 3. The lists generate upcoming sessions before reading (same results as
--    00021 otherwise).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.verification_sessions_overview(p_branch_id UUID)
RETURNS TABLE (session_id UUID, title TEXT, starts_at TIMESTAMPTZ, ends_at TIMESTAMPTZ, status TEXT,
               notes TEXT, includes_all_members BOOLEAN, participants INTEGER, checked_in INTEGER,
               not_checked_in INTEGER, needs_review INTEGER, cancel_reason TEXT, server_now TIMESTAMPTZ)
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
BEGIN
    IF NOT public.has_branch_permission(p_branch_id, 'schedules.create_session') THEN
        RAISE EXCEPTION 'You do not have permission to manage check-ins.' USING ERRCODE = '42501';
    END IF;
    PERFORM public.refresh_check_in_schedules(p_branch_id);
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

CREATE OR REPLACE FUNCTION public.my_verification_sessions(p_branch_id UUID DEFAULT NULL)
RETURNS TABLE (session_id UUID, branch_id UUID, title TEXT, starts_at TIMESTAMPTZ, ends_at TIMESTAMPTZ,
               status TEXT, notes TEXT, attendance_status TEXT, verification_status TEXT,
               checked_in_at TIMESTAMPTZ, checked_out_at TIMESTAMPTZ, cancel_reason TEXT, server_now TIMESTAMPTZ)
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE b UUID;
BEGIN
    FOR b IN SELECT DISTINCT uba.branch_id FROM public.user_branch_assignments uba
             WHERE uba.user_id = auth.uid() AND uba.is_active
               AND (p_branch_id IS NULL OR uba.branch_id = p_branch_id)
    LOOP
        PERFORM public.refresh_check_in_schedules(b);
    END LOOP;
    RETURN QUERY
    SELECT s.id, s.branch_id, s.title, s.start_time, s.end_time,
           public.check_in_state(s.status, s.start_time, s.end_time),
           s.notes, r.status, r.overall_verification_status, r.check_in_time, r.check_out_time,
           s.cancel_reason, now()
    FROM public.schedule_sessions s
    LEFT JOIN public.attendance_records r ON r.session_id = s.id AND r.user_id = auth.uid()
    WHERE s.session_kind = 'verification'
      AND (p_branch_id IS NULL OR s.branch_id = p_branch_id)
      AND s.end_time > now() - INTERVAL '30 days'
      AND EXISTS (SELECT 1 FROM public.user_branch_assignments uba
                  WHERE uba.user_id = auth.uid() AND uba.branch_id = s.branch_id AND uba.is_active)
      AND (r.id IS NOT NULL OR public.check_in_session_is_for(s.id, auth.uid()))
    ORDER BY s.start_time
    LIMIT 300;
END;
$$;

-- ---------------------------------------------------------------------------
-- 4. Leaving a branch and handing it over
-- ---------------------------------------------------------------------------
-- Admins can leave only if the branch keeps an admin: the branch owner first
-- hands the branch over (hand_over_branch); other admins may leave while the
-- owner remains.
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
    IF EXISTS (SELECT 1 FROM public.branches WHERE id = p_branch_id AND created_by = v_uid) THEN
        RAISE EXCEPTION 'You manage this branch. Hand it over to another member before you leave.' USING ERRCODE = '42501';
    END IF;
    IF public.user_manages_branch(v_uid, p_branch_id)
       AND NOT EXISTS (SELECT 1 FROM public.branches WHERE id = p_branch_id AND created_by IS NOT NULL AND created_by <> v_uid)
       AND NOT EXISTS (SELECT 1 FROM public.user_branch_assignments
                       WHERE branch_id = p_branch_id AND is_active AND user_id <> v_uid
                         AND role IN ('branch_manager', 'branch_admin', 'web_admin')) THEN
        RAISE EXCEPTION 'You are the last admin of this branch. Hand it over to another member before you leave.' USING ERRCODE = '42501';
    END IF;
    UPDATE public.user_branch_assignments
    SET is_active = FALSE, effective_to = timezone('utc', now())
    WHERE user_id = v_uid AND branch_id = p_branch_id AND is_active;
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

-- The branch owner makes an active member the new owner and admin, then
-- leaves the branch. One transaction: the branch is never without an admin.
CREATE OR REPLACE FUNCTION public.hand_over_branch(p_branch_id UUID, p_new_admin UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_branch TEXT;
BEGIN
    IF v_uid IS NULL OR NOT EXISTS (SELECT 1 FROM public.branches WHERE id = p_branch_id AND created_by = v_uid) THEN
        RAISE EXCEPTION 'Only the branch owner can hand the branch over.' USING ERRCODE = '42501';
    END IF;
    IF p_new_admin IS NULL OR p_new_admin = v_uid THEN
        RAISE EXCEPTION 'Choose another member.' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.user_branch_assignments
                   WHERE user_id = p_new_admin AND branch_id = p_branch_id AND is_active) THEN
        RAISE EXCEPTION 'The new admin must be an active member of this branch.' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT 1 FROM public.profiles WHERE id = p_new_admin AND account_status IN ('deactivated', 'suspended')) THEN
        RAISE EXCEPTION 'That account is not active.' USING ERRCODE = '22023';
    END IF;

    UPDATE public.user_branch_assignments SET role = 'branch_manager'
    WHERE user_id = p_new_admin AND branch_id = p_branch_id AND is_active AND role = 'member';
    UPDATE public.branches SET created_by = p_new_admin WHERE id = p_branch_id;
    UPDATE public.user_branch_assignments
    SET is_active = FALSE, effective_to = timezone('utc', now())
    WHERE user_id = v_uid AND branch_id = p_branch_id AND is_active;
    DELETE FROM public.branch_role_members WHERE user_id = v_uid AND branch_id = p_branch_id;

    SELECT COALESCE(display_name, name) INTO v_branch FROM public.branches WHERE id = p_branch_id;
    PERFORM public.notify_users(ARRAY[p_new_admin], 'role', 'You are now the branch admin',
        'You now manage ' || COALESCE(v_branch, 'the branch') || '.',
        jsonb_build_object('branch_id', p_branch_id, 'route', '/manager/dashboard'));
    PERFORM public.notify_users(ARRAY[v_uid], 'system', 'You left the branch',
        'You handed ' || COALESCE(v_branch, 'the branch') || ' over and are no longer a member.',
        jsonb_build_object('branch_id', p_branch_id));
    INSERT INTO public.audit_logs (actor_id, branch_id, action, target_entity, target_id, changes)
    VALUES (v_uid, p_branch_id, 'branch_handed_over', 'branches', p_new_admin, '{}'::jsonb);
END;
$$;
REVOKE ALL ON FUNCTION public.hand_over_branch(UUID, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.hand_over_branch(UUID, UUID) TO authenticated;

NOTIFY pgrst, 'reload schema';
