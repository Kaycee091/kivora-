-- ============================================================================
-- 00015_production_hardening.sql
-- ----------------------------------------------------------------------------
-- Brings the live database to a single, known-good state regardless of which of
-- migrations 00001-00014 were actually applied (the live project was found to be
-- missing 00008 and 00013, and earlier "fix" migrations left over-permissive
-- policies behind). Safe to run more than once.
--
-- What it does:
--   1. Repairs schema drift (missing columns, nullable expiry/max-uses).
--   2. Separates sign-up codes from password-reset codes.
--   3. Drops EVERY RLS policy in the public schema and recreates a reviewed set.
--      In particular it removes:
--        * "assignments_insert_clean"  - let any user make themselves a branch manager
--        * "allow_all_inserts_configs" - WITH CHECK (... OR true)
--        * "allow_all_inserts_codes"   - let any user add invite codes to any branch
--   4. Moves every privileged write (branch creation, membership request/review,
--      attendance check-in/out) behind SECURITY DEFINER RPCs that derive the
--      caller from auth.uid() instead of trusting a user id sent by the client.
--   5. Locks down helper functions that leaked data to any signed-in user
--      (get_auth_user_by_email, create_branch_atomic).
--
-- How to apply: Supabase Dashboard -> SQL Editor -> paste this file -> Run
--               (or `supabase db push` if you use the CLI).
-- ============================================================================

BEGIN;

-- ----------------------------------------------------------------------------
-- 1. Schema drift repair
-- ----------------------------------------------------------------------------
ALTER TABLE public.organizations
    ADD COLUMN IF NOT EXISTS created_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE public.branch_membership_requests
    ADD COLUMN IF NOT EXISTS submitted_data JSONB NOT NULL DEFAULT '{}'::jsonb,
    ADD COLUMN IF NOT EXISTS photo_url TEXT;

-- Branch-local timezone used to bucket "today's" attendance.
ALTER TABLE public.branches
    ADD COLUMN IF NOT EXISTS timezone TEXT NOT NULL DEFAULT 'UTC';

-- A NULL expiry / max_uses now means "never expires" / "unlimited". The mobile
-- app already offers those options but the NOT NULL constraints rejected them.
ALTER TABLE public.branch_invite_codes ALTER COLUMN expires_at DROP NOT NULL;
ALTER TABLE public.branch_invite_codes ALTER COLUMN max_uses DROP NOT NULL;

-- Unique indexes are only added when existing data already satisfies them, so
-- this migration never fails (or modifies rows) because of legacy duplicates.
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM public.branch_invite_codes
               GROUP BY UPPER(TRIM(code)) HAVING COUNT(*) > 1) THEN
        RAISE NOTICE 'Skipped uq_branch_invite_codes_code_upper: duplicate invite codes exist. Resolve them, then re-run this migration.';
    ELSE
        CREATE UNIQUE INDEX IF NOT EXISTS uq_branch_invite_codes_code_upper
            ON public.branch_invite_codes (UPPER(TRIM(code)));
    END IF;

    IF EXISTS (SELECT 1 FROM public.branch_membership_requests WHERE status = 'pending'
               GROUP BY branch_id, user_id HAVING COUNT(*) > 1) THEN
        RAISE NOTICE 'Skipped uq_branch_membership_pending: duplicate pending requests exist. Resolve them, then re-run this migration.';
    ELSE
        CREATE UNIQUE INDEX IF NOT EXISTS uq_branch_membership_pending
            ON public.branch_membership_requests (branch_id, user_id)
            WHERE status = 'pending';
    END IF;
END $$;

-- Auto-created "Daily Attendance" sessions, one per branch per local day.
ALTER TABLE public.schedule_sessions
    ADD COLUMN IF NOT EXISTS is_auto_daily BOOLEAN NOT NULL DEFAULT FALSE;
CREATE UNIQUE INDEX IF NOT EXISTS uq_schedule_sessions_auto_daily
    ON public.schedule_sessions (branch_id, start_time)
    WHERE is_auto_daily;

CREATE INDEX IF NOT EXISTS idx_attendance_records_session ON public.attendance_records (session_id);
CREATE INDEX IF NOT EXISTS idx_verification_logs_user ON public.verification_logs (user_id, created_at);

-- ----------------------------------------------------------------------------
-- 2. Email verification codes: one row per (email, purpose)
-- ----------------------------------------------------------------------------
ALTER TABLE public.email_verification_codes
    ADD COLUMN IF NOT EXISTS purpose TEXT NOT NULL DEFAULT 'signup';

DO $$
DECLARE
    v_pk_name TEXT;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'public.email_verification_codes'::regclass
          AND conname = 'email_verification_codes_purpose_check'
    ) THEN
        ALTER TABLE public.email_verification_codes
            ADD CONSTRAINT email_verification_codes_purpose_check
            CHECK (purpose IN ('signup', 'password_reset'));
    END IF;

    -- Widen the primary key from (email) to (email, purpose).
    SELECT conname INTO v_pk_name FROM pg_constraint
    WHERE conrelid = 'public.email_verification_codes'::regclass
      AND contype = 'p'
      AND array_length(conkey, 1) = 1;
    IF v_pk_name IS NOT NULL THEN
        EXECUTE format('ALTER TABLE public.email_verification_codes DROP CONSTRAINT %I', v_pk_name);
        ALTER TABLE public.email_verification_codes ADD PRIMARY KEY (email, purpose);
    END IF;
END;
$$;

ALTER TABLE public.email_verification_codes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.email_verification_codes FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.email_verification_codes TO service_role;

-- Only the server (service role) may look up auth users by email. 00014 had
-- granted this to every signed-in user, which allowed account enumeration.
CREATE OR REPLACE FUNCTION public.get_auth_user_by_email(p_email TEXT)
RETURNS TABLE (id UUID, email_confirmed_at TIMESTAMPTZ)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT u.id, u.email_confirmed_at
    FROM auth.users u
    WHERE lower(u.email) = lower(p_email)
    LIMIT 1;
$$;
REVOKE ALL ON FUNCTION public.get_auth_user_by_email(TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_auth_user_by_email(TEXT) TO service_role;

-- create_branch_atomic trusted a caller-supplied p_user_id and was granted to
-- every signed-in user. Replaced by public.create_branch() below.
DROP FUNCTION IF EXISTS public.create_branch_atomic(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, UUID, TEXT);

-- ----------------------------------------------------------------------------
-- 3. RLS helper functions (SECURITY DEFINER => no policy recursion)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.is_branch_manager(lookup_branch_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.branches b
        WHERE b.id = lookup_branch_id AND b.created_by = auth.uid()
    )
    OR EXISTS (
        SELECT 1 FROM public.user_branch_assignments uba
        WHERE uba.user_id = auth.uid()
          AND uba.branch_id = lookup_branch_id
          AND uba.is_active
          AND uba.role IN ('branch_manager', 'branch_admin', 'web_admin')
    );
$$;

CREATE OR REPLACE FUNCTION public.is_branch_member(lookup_branch_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.user_branch_assignments
        WHERE user_id = auth.uid()
          AND branch_id = lookup_branch_id
          AND is_active
    );
$$;

CREATE OR REPLACE FUNCTION public.has_branch_membership_request(lookup_branch_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.branch_membership_requests
        WHERE user_id = auth.uid() AND branch_id = lookup_branch_id
    );
$$;

CREATE OR REPLACE FUNCTION public.shares_active_branch_with(target_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.user_branch_assignments u1
        JOIN public.user_branch_assignments u2 ON u1.branch_id = u2.branch_id
        WHERE u1.user_id = auth.uid()
          AND u2.user_id = target_user_id
          AND u1.is_active AND u2.is_active
    );
$$;

-- True when the caller manages a branch the target belongs to or applied to.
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
    );
$$;

REVOKE ALL ON FUNCTION public.is_branch_manager(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_branch_member(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.has_branch_membership_request(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.shares_active_branch_with(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.manages_user(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_branch_manager(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_branch_member(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.has_branch_membership_request(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.shares_active_branch_with(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.manages_user(UUID) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 4. Table privileges: anon gets nothing; authenticated is governed by RLS
-- ----------------------------------------------------------------------------
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO authenticated;
GRANT ALL ON ALL TABLES IN SCHEMA public TO service_role;
REVOKE ALL ON public.email_verification_codes FROM authenticated;

ALTER TABLE public.permissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.branch_id_form_configs ENABLE ROW LEVEL SECURITY;
DO $$
DECLARE t RECORD;
BEGIN
    FOR t IN SELECT tablename FROM pg_tables WHERE schemaname = 'public' LOOP
        EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t.tablename);
    END LOOP;
END;
$$;

-- ----------------------------------------------------------------------------
-- 5. Drop every existing policy in public and recreate a reviewed set
-- ----------------------------------------------------------------------------
DO $$
DECLARE pol RECORD;
BEGIN
    FOR pol IN SELECT tablename, policyname FROM pg_policies WHERE schemaname = 'public' LOOP
        EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', pol.policyname, pol.tablename);
    END LOOP;
END;
$$;

-- profiles
CREATE POLICY profiles_select ON public.profiles FOR SELECT TO authenticated
    USING (id = auth.uid() OR public.shares_active_branch_with(id) OR public.manages_user(id));
CREATE POLICY profiles_insert_own ON public.profiles FOR INSERT TO authenticated
    WITH CHECK (id = auth.uid());
CREATE POLICY profiles_update_own ON public.profiles FOR UPDATE TO authenticated
    USING (id = auth.uid()) WITH CHECK (id = auth.uid());

-- organizations
CREATE POLICY organizations_select ON public.organizations FOR SELECT TO authenticated
    USING (
        created_by = auth.uid()
        OR EXISTS (
            SELECT 1 FROM public.branches b
            WHERE b.organization_id = organizations.id
              AND (public.is_branch_member(b.id) OR public.is_branch_manager(b.id)
                   OR public.has_branch_membership_request(b.id))
        )
    );
CREATE POLICY organizations_update_owner ON public.organizations FOR UPDATE TO authenticated
    USING (created_by = auth.uid()) WITH CHECK (created_by = auth.uid());

-- branches (creation goes through public.create_branch)
CREATE POLICY branches_select ON public.branches FOR SELECT TO authenticated
    USING (public.is_branch_member(id) OR public.is_branch_manager(id) OR public.has_branch_membership_request(id));
CREATE POLICY branches_update_manager ON public.branches FOR UPDATE TO authenticated
    USING (public.is_branch_manager(id)) WITH CHECK (public.is_branch_manager(id));

-- user_branch_assignments (inserted only by SECURITY DEFINER code)
CREATE POLICY assignments_select ON public.user_branch_assignments FOR SELECT TO authenticated
    USING (user_id = auth.uid() OR public.is_branch_manager(branch_id));
CREATE POLICY assignments_update_members ON public.user_branch_assignments FOR UPDATE TO authenticated
    USING (role = 'member' AND user_id <> auth.uid() AND public.is_branch_manager(branch_id))
    WITH CHECK (role = 'member' AND user_id <> auth.uid() AND public.is_branch_manager(branch_id));

-- branch_invite_codes
CREATE POLICY invite_codes_select_manager ON public.branch_invite_codes FOR SELECT TO authenticated
    USING (public.is_branch_manager(branch_id));
CREATE POLICY invite_codes_insert_manager ON public.branch_invite_codes FOR INSERT TO authenticated
    WITH CHECK (
        created_by = auth.uid()
        AND public.is_branch_manager(branch_id)
        AND allowed_roles <@ ARRAY['member']::TEXT[]
        AND used_count = 0
    );
CREATE POLICY invite_codes_update_manager ON public.branch_invite_codes FOR UPDATE TO authenticated
    USING (public.is_branch_manager(branch_id))
    WITH CHECK (public.is_branch_manager(branch_id) AND allowed_roles <@ ARRAY['member']::TEXT[]);

-- branch_membership_requests (written only through RPCs)
CREATE POLICY membership_requests_select ON public.branch_membership_requests FOR SELECT TO authenticated
    USING (user_id = auth.uid() OR public.is_branch_manager(branch_id));

-- branch_id_form_configs (applicants receive fields via validate_branch_invite_code)
CREATE POLICY form_configs_select ON public.branch_id_form_configs FOR SELECT TO authenticated
    USING (public.is_branch_member(branch_id) OR public.is_branch_manager(branch_id)
           OR public.has_branch_membership_request(branch_id));
CREATE POLICY form_configs_insert_manager ON public.branch_id_form_configs FOR INSERT TO authenticated
    WITH CHECK (public.is_branch_manager(branch_id));
CREATE POLICY form_configs_update_manager ON public.branch_id_form_configs FOR UPDATE TO authenticated
    USING (public.is_branch_manager(branch_id)) WITH CHECK (public.is_branch_manager(branch_id));

-- identity_documents
CREATE POLICY identity_documents_select ON public.identity_documents FOR SELECT TO authenticated
    USING (user_id = auth.uid() OR public.manages_user(user_id));
CREATE POLICY identity_documents_insert_own ON public.identity_documents FOR INSERT TO authenticated
    WITH CHECK (user_id = auth.uid() AND review_status = 'pending_review' AND reviewed_by IS NULL);
CREATE POLICY identity_documents_delete_own_pending ON public.identity_documents FOR DELETE TO authenticated
    USING (user_id = auth.uid() AND review_status = 'pending_review');
CREATE POLICY identity_documents_review ON public.identity_documents FOR UPDATE TO authenticated
    USING (public.manages_user(user_id) AND user_id <> auth.uid())
    WITH CHECK (public.manages_user(user_id) AND user_id <> auth.uid());

-- departments / classes / schedules
CREATE POLICY departments_select ON public.departments FOR SELECT TO authenticated
    USING (public.is_branch_member(branch_id) OR public.is_branch_manager(branch_id));
CREATE POLICY departments_manage ON public.departments FOR ALL TO authenticated
    USING (public.is_branch_manager(branch_id)) WITH CHECK (public.is_branch_manager(branch_id));
CREATE POLICY classes_select ON public.classes FOR SELECT TO authenticated
    USING (public.is_branch_member(branch_id) OR public.is_branch_manager(branch_id));
CREATE POLICY classes_manage ON public.classes FOR ALL TO authenticated
    USING (public.is_branch_manager(branch_id)) WITH CHECK (public.is_branch_manager(branch_id));
CREATE POLICY sessions_select ON public.schedule_sessions FOR SELECT TO authenticated
    USING (public.is_branch_member(branch_id) OR public.is_branch_manager(branch_id));
CREATE POLICY sessions_manage ON public.schedule_sessions FOR ALL TO authenticated
    USING (public.is_branch_manager(branch_id)) WITH CHECK (public.is_branch_manager(branch_id));
CREATE POLICY session_assignments_select ON public.session_assignments FOR SELECT TO authenticated
    USING (
        user_id = auth.uid()
        OR EXISTS (SELECT 1 FROM public.schedule_sessions s
                   WHERE s.id = session_assignments.session_id AND public.is_branch_manager(s.branch_id))
    );
CREATE POLICY session_assignments_manage ON public.session_assignments FOR ALL TO authenticated
    USING (EXISTS (SELECT 1 FROM public.schedule_sessions s
                   WHERE s.id = session_assignments.session_id AND public.is_branch_manager(s.branch_id)))
    WITH CHECK (EXISTS (SELECT 1 FROM public.schedule_sessions s
                        WHERE s.id = session_assignments.session_id AND public.is_branch_manager(s.branch_id)));

-- attendance (members write only through record_attendance RPC)
CREATE POLICY attendance_records_select ON public.attendance_records FOR SELECT TO authenticated
    USING (user_id = auth.uid() OR public.is_branch_manager(branch_id));
CREATE POLICY attendance_records_manager_update ON public.attendance_records FOR UPDATE TO authenticated
    USING (public.is_branch_manager(branch_id)) WITH CHECK (public.is_branch_manager(branch_id));
CREATE POLICY attendance_events_select ON public.attendance_events FOR SELECT TO authenticated
    USING (EXISTS (SELECT 1 FROM public.attendance_records ar
                   WHERE ar.id = attendance_events.attendance_record_id
                     AND (ar.user_id = auth.uid() OR public.is_branch_manager(ar.branch_id))));
CREATE POLICY verification_logs_select ON public.verification_logs FOR SELECT TO authenticated
    USING (
        user_id = auth.uid()
        OR EXISTS (SELECT 1 FROM public.attendance_records ar
                   WHERE ar.id = verification_logs.attendance_record_id AND public.is_branch_manager(ar.branch_id))
        OR public.manages_user(user_id)
    );

-- requests
CREATE POLICY leave_requests_select ON public.leave_requests FOR SELECT TO authenticated
    USING (user_id = auth.uid() OR public.is_branch_manager(branch_id));
CREATE POLICY leave_requests_insert_own ON public.leave_requests FOR INSERT TO authenticated
    WITH CHECK (user_id = auth.uid() AND public.is_branch_member(branch_id)
                AND status = 'pending' AND reviewed_by IS NULL AND reviewed_at IS NULL);
CREATE POLICY leave_requests_review ON public.leave_requests FOR UPDATE TO authenticated
    USING (public.is_branch_manager(branch_id) AND user_id <> auth.uid())
    WITH CHECK (public.is_branch_manager(branch_id) AND user_id <> auth.uid());

CREATE POLICY correction_requests_select ON public.correction_requests FOR SELECT TO authenticated
    USING (
        user_id = auth.uid()
        OR EXISTS (SELECT 1 FROM public.attendance_records ar
                   WHERE ar.id = correction_requests.attendance_record_id AND public.is_branch_manager(ar.branch_id))
    );
CREATE POLICY correction_requests_insert_own ON public.correction_requests FOR INSERT TO authenticated
    WITH CHECK (
        user_id = auth.uid() AND status = 'pending' AND reviewed_by IS NULL
        AND EXISTS (SELECT 1 FROM public.attendance_records ar
                    WHERE ar.id = correction_requests.attendance_record_id AND ar.user_id = auth.uid())
    );
CREATE POLICY correction_requests_review ON public.correction_requests FOR UPDATE TO authenticated
    USING (user_id <> auth.uid() AND EXISTS (SELECT 1 FROM public.attendance_records ar
                   WHERE ar.id = correction_requests.attendance_record_id AND public.is_branch_manager(ar.branch_id)))
    WITH CHECK (user_id <> auth.uid() AND EXISTS (SELECT 1 FROM public.attendance_records ar
                   WHERE ar.id = correction_requests.attendance_record_id AND public.is_branch_manager(ar.branch_id)));

CREATE POLICY transfer_requests_select ON public.transfer_requests FOR SELECT TO authenticated
    USING (user_id = auth.uid() OR public.is_branch_manager(source_branch_id) OR public.is_branch_manager(target_branch_id));
CREATE POLICY transfer_requests_insert_own ON public.transfer_requests FOR INSERT TO authenticated
    WITH CHECK (user_id = auth.uid() AND public.is_branch_member(source_branch_id)
                AND status = 'pending' AND reviewed_by IS NULL);
CREATE POLICY transfer_requests_review ON public.transfer_requests FOR UPDATE TO authenticated
    USING (user_id <> auth.uid() AND (public.is_branch_manager(source_branch_id) OR public.is_branch_manager(target_branch_id)))
    WITH CHECK (user_id <> auth.uid() AND (public.is_branch_manager(source_branch_id) OR public.is_branch_manager(target_branch_id)));

-- announcements & notifications
CREATE POLICY announcements_select ON public.announcements FOR SELECT TO authenticated
    USING (public.is_branch_member(branch_id) OR public.is_branch_manager(branch_id));
CREATE POLICY announcements_insert_manager ON public.announcements FOR INSERT TO authenticated
    WITH CHECK (author_id = auth.uid() AND public.is_branch_manager(branch_id));
CREATE POLICY announcements_modify_manager ON public.announcements FOR UPDATE TO authenticated
    USING (public.is_branch_manager(branch_id)) WITH CHECK (public.is_branch_manager(branch_id));
CREATE POLICY announcements_delete_manager ON public.announcements FOR DELETE TO authenticated
    USING (public.is_branch_manager(branch_id));

CREATE POLICY notifications_select_own ON public.notifications FOR SELECT TO authenticated
    USING (user_id = auth.uid());
CREATE POLICY notifications_update_own ON public.notifications FOR UPDATE TO authenticated
    USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());
CREATE POLICY notifications_delete_own ON public.notifications FOR DELETE TO authenticated
    USING (user_id = auth.uid());

-- audit logs (append-only)
CREATE POLICY audit_logs_select_manager ON public.audit_logs FOR SELECT TO authenticated
    USING (branch_id IS NOT NULL AND public.is_branch_manager(branch_id));
CREATE POLICY audit_logs_insert_self ON public.audit_logs FOR INSERT TO authenticated
    WITH CHECK (actor_id = auth.uid()
                AND (branch_id IS NULL OR public.is_branch_member(branch_id) OR public.is_branch_manager(branch_id)));

-- roles & permissions
CREATE POLICY permissions_select ON public.permissions FOR SELECT TO authenticated USING (TRUE);
CREATE POLICY role_definitions_select ON public.role_definitions FOR SELECT TO authenticated
    USING (branch_id IS NULL OR public.is_branch_member(branch_id) OR public.is_branch_manager(branch_id));
CREATE POLICY role_definitions_manage ON public.role_definitions FOR ALL TO authenticated
    USING (branch_id IS NOT NULL AND public.is_branch_manager(branch_id))
    WITH CHECK (branch_id IS NOT NULL AND public.is_branch_manager(branch_id) AND NOT is_system_role);
CREATE POLICY role_permissions_select ON public.role_permissions FOR SELECT TO authenticated
    USING (EXISTS (SELECT 1 FROM public.role_definitions rd WHERE rd.id = role_permissions.role_id
                   AND (rd.branch_id IS NULL OR public.is_branch_member(rd.branch_id) OR public.is_branch_manager(rd.branch_id))));
CREATE POLICY role_permissions_manage ON public.role_permissions FOR ALL TO authenticated
    USING (EXISTS (SELECT 1 FROM public.role_definitions rd WHERE rd.id = role_permissions.role_id
                   AND rd.branch_id IS NOT NULL AND public.is_branch_manager(rd.branch_id)))
    WITH CHECK (EXISTS (SELECT 1 FROM public.role_definitions rd WHERE rd.id = role_permissions.role_id
                   AND rd.branch_id IS NOT NULL AND public.is_branch_manager(rd.branch_id)));

-- email_verification_codes: RLS on, intentionally no policies (service role only).

-- ----------------------------------------------------------------------------
-- 6. Integrity triggers
-- ----------------------------------------------------------------------------
-- Users may edit their own profile, but not their account status or email.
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
    IF NEW.account_status IS DISTINCT FROM OLD.account_status THEN
        RAISE EXCEPTION 'Account status can only be changed by an administrator.';
    END IF;
    IF NEW.email IS DISTINCT FROM OLD.email THEN
        RAISE EXCEPTION 'Email address cannot be changed from the app.';
    END IF;
    NEW.updated_at := timezone('utc', now());
    RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_profile_update_integrity ON public.profiles;
CREATE TRIGGER trg_profile_update_integrity
    BEFORE UPDATE ON public.profiles
    FOR EACH ROW EXECUTE FUNCTION public.check_profile_update_integrity();

-- Invite usage counter (runs as definer so applicants need no UPDATE right).
CREATE OR REPLACE FUNCTION public.handle_membership_request_invite_increment()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
BEGIN
    IF NEW.invite_code_id IS NOT NULL THEN
        UPDATE public.branch_invite_codes SET used_count = used_count + 1 WHERE id = NEW.invite_code_id;
    END IF;
    RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_membership_invite_increment ON public.branch_membership_requests;
CREATE TRIGGER trg_membership_invite_increment
    AFTER INSERT ON public.branch_membership_requests
    FOR EACH ROW EXECUTE FUNCTION public.handle_membership_request_invite_increment();

-- On approval: enforce one active member branch, then (re)activate this one.
-- The previous version used ON CONFLICT DO NOTHING against the single-active-
-- member index, so a member who already belonged to a branch was silently never
-- assigned to the new one.
CREATE OR REPLACE FUNCTION public.handle_membership_request_approval()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_existing UUID;
BEGIN
    IF NEW.status = 'approved' AND OLD.status IS DISTINCT FROM 'approved' THEN
        IF EXISTS (
            SELECT 1 FROM public.user_branch_assignments
            WHERE user_id = NEW.user_id AND branch_id = NEW.branch_id AND is_active
              AND role IN ('branch_manager', 'branch_admin', 'web_admin')
        ) THEN
            RETURN NEW; -- already manages this branch
        END IF;

        UPDATE public.user_branch_assignments
        SET is_active = FALSE, effective_to = timezone('utc', now())
        WHERE user_id = NEW.user_id AND role = 'member' AND is_active AND branch_id <> NEW.branch_id;

        SELECT id INTO v_existing FROM public.user_branch_assignments
        WHERE user_id = NEW.user_id AND branch_id = NEW.branch_id AND role = 'member'
        ORDER BY created_at DESC LIMIT 1;

        IF v_existing IS NOT NULL THEN
            UPDATE public.user_branch_assignments
            SET is_active = TRUE, effective_from = timezone('utc', now()), effective_to = NULL
            WHERE id = v_existing;
        ELSE
            INSERT INTO public.user_branch_assignments (user_id, branch_id, role, is_active, effective_from)
            VALUES (NEW.user_id, NEW.branch_id, 'member', TRUE, timezone('utc', now()));
        END IF;
    END IF;
    RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_membership_approval_assignment ON public.branch_membership_requests;
CREATE TRIGGER trg_membership_approval_assignment
    AFTER UPDATE ON public.branch_membership_requests
    FOR EACH ROW EXECUTE FUNCTION public.handle_membership_request_approval();

-- Fan out announcements to members as in-app notifications.
CREATE OR REPLACE FUNCTION public.handle_announcement_notifications()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
BEGIN
    INSERT INTO public.notifications (user_id, category, title, body, data_payload)
    SELECT DISTINCT uba.user_id, 'announcement', NEW.title, LEFT(NEW.content, 500),
           jsonb_build_object('announcement_id', NEW.id, 'branch_id', NEW.branch_id)
    FROM public.user_branch_assignments uba
    WHERE uba.branch_id = NEW.branch_id AND uba.is_active AND uba.user_id <> NEW.author_id
      AND (NEW.target_role = 'all' OR uba.role = NEW.target_role
           OR (NEW.target_role = 'member' AND uba.role = 'member'));
    RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_announcement_notifications ON public.announcements;
CREATE TRIGGER trg_announcement_notifications
    AFTER INSERT ON public.announcements
    FOR EACH ROW EXECUTE FUNCTION public.handle_announcement_notifications();

REVOKE ALL ON FUNCTION public.check_profile_update_integrity() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.handle_membership_request_invite_increment() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.handle_membership_request_approval() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.handle_announcement_notifications() FROM PUBLIC, anon, authenticated;

-- ----------------------------------------------------------------------------
-- 7. Default identification form
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.default_id_form_fields()
RETURNS JSONB
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT '[
        {"id": "photo", "label": "Identity Photo", "type": "photo", "isRequired": true, "isEnabled": true, "order": 0},
        {"id": "full_name", "label": "Full Name", "type": "text", "isRequired": true, "isEnabled": true, "order": 1},
        {"id": "email", "label": "Email Address", "type": "email", "isRequired": true, "isEnabled": true, "order": 2},
        {"id": "phone", "label": "Phone Number", "type": "phone", "isRequired": true, "isEnabled": true, "order": 3},
        {"id": "student_id", "label": "Student / Employee ID", "type": "text", "isRequired": true, "isEnabled": true, "order": 4}
    ]'::jsonb;
$$;

-- Backfill branches that were created without a form config.
INSERT INTO public.branch_id_form_configs (branch_id, fields)
SELECT b.id, public.default_id_form_fields()
FROM public.branches b
WHERE NOT EXISTS (SELECT 1 FROM public.branch_id_form_configs c WHERE c.branch_id = b.id);

-- ----------------------------------------------------------------------------
-- 8. RPC: create_branch  (caller becomes the branch manager)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.generate_invite_code(p_seed TEXT DEFAULT NULL)
RETURNS TEXT
LANGUAGE plpgsql
VOLATILE
SET search_path = public, pg_temp
AS $$
DECLARE
    v_alphabet CONSTANT TEXT := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    v_prefix TEXT;
    v_suffix TEXT;
    v_code TEXT;
    i INT;
BEGIN
    v_prefix := LEFT(regexp_replace(UPPER(COALESCE(p_seed, '')), '[^A-Z0-9]', '', 'g'), 5);
    IF v_prefix = '' THEN v_prefix := 'KIV'; END IF;
    LOOP
        v_suffix := '';
        FOR i IN 1..6 LOOP
            v_suffix := v_suffix || substr(v_alphabet, 1 + floor(random() * length(v_alphabet))::INT, 1);
        END LOOP;
        v_code := v_prefix || '-' || v_suffix;
        EXIT WHEN NOT EXISTS (SELECT 1 FROM public.branch_invite_codes WHERE UPPER(TRIM(code)) = v_code);
    END LOOP;
    RETURN v_code;
END;
$$;
REVOKE ALL ON FUNCTION public.generate_invite_code(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.generate_invite_code(TEXT) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.create_branch(
    p_name TEXT,
    p_org_type TEXT DEFAULT 'school',
    p_address TEXT DEFAULT NULL,
    p_contact_phone TEXT DEFAULT NULL,
    p_contact_email TEXT DEFAULT NULL,
    p_description TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_name TEXT := TRIM(COALESCE(p_name, ''));
    v_org_id UUID;
    v_branch public.branches%ROWTYPE;
    v_code TEXT;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'You must be signed in to create a branch.' USING ERRCODE = '42501';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM auth.users WHERE id = v_uid AND email_confirmed_at IS NOT NULL) THEN
        RAISE EXCEPTION 'Please verify your email address before creating a branch.' USING ERRCODE = '42501';
    END IF;
    IF length(v_name) < 2 OR length(v_name) > 120 THEN
        RAISE EXCEPTION 'Branch name must be between 2 and 120 characters.' USING ERRCODE = '22023';
    END IF;

    -- Make sure the creator has a profile row (older accounts may predate the trigger).
    INSERT INTO public.profiles (id, full_name, email)
    SELECT u.id,
           COALESCE(NULLIF(TRIM(u.raw_user_meta_data->>'full_name'), ''), split_part(u.email, '@', 1)),
           u.email
    FROM auth.users u WHERE u.id = v_uid
    ON CONFLICT (id) DO NOTHING;

    -- Idempotency: a double-tap or retry within 2 minutes returns the same branch.
    SELECT * INTO v_branch FROM public.branches
    WHERE created_by = v_uid AND lower(name) = lower(v_name)
      AND created_at > timezone('utc', now()) - INTERVAL '2 minutes'
    ORDER BY created_at DESC LIMIT 1;

    IF v_branch.id IS NULL THEN
        v_code := public.generate_invite_code(v_name);

        INSERT INTO public.organizations (name, organization_type, created_by)
        VALUES (v_name, LOWER(COALESCE(NULLIF(TRIM(p_org_type), ''), 'school')), v_uid)
        RETURNING id INTO v_org_id;

        INSERT INTO public.branches (organization_id, name, branch_code, description, address,
                                     contact_phone, contact_email, created_by)
        VALUES (v_org_id, v_name, v_code, NULLIF(TRIM(p_description), ''), NULLIF(TRIM(p_address), ''),
                NULLIF(TRIM(p_contact_phone), ''), NULLIF(TRIM(p_contact_email), ''), v_uid)
        RETURNING * INTO v_branch;

        INSERT INTO public.user_branch_assignments (user_id, branch_id, role, is_active)
        VALUES (v_uid, v_branch.id, 'branch_manager', TRUE);

        INSERT INTO public.branch_invite_codes (branch_id, code, created_by, allowed_roles, max_uses, expires_at)
        VALUES (v_branch.id, v_code, v_uid, ARRAY['member'], NULL, NULL);

        INSERT INTO public.branch_id_form_configs (branch_id, fields)
        VALUES (v_branch.id, public.default_id_form_fields())
        ON CONFLICT (branch_id) DO NOTHING;

        INSERT INTO public.audit_logs (actor_id, branch_id, action, target_entity, target_id, changes)
        VALUES (v_uid, v_branch.id, 'branch.created', 'branches', v_branch.id,
                jsonb_build_object('name', v_name));
    END IF;

    RETURN jsonb_build_object(
        'id', v_branch.id,
        'organization_id', v_branch.organization_id,
        'name', v_branch.name,
        'organization_type', LOWER(COALESCE(NULLIF(TRIM(p_org_type), ''), 'school')),
        'branch_code', v_branch.branch_code,
        'description', COALESCE(v_branch.description, ''),
        'address', COALESCE(v_branch.address, ''),
        'contact_phone', COALESCE(v_branch.contact_phone, ''),
        'contact_email', COALESCE(v_branch.contact_email, ''),
        'created_by', v_branch.created_by
    );
END;
$$;
REVOKE ALL ON FUNCTION public.create_branch(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_branch(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO authenticated;

-- ----------------------------------------------------------------------------
-- 9. RPC: validate_branch_invite_code  (return shape changed => drop first)
-- ----------------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.validate_branch_invite_code(TEXT);
CREATE FUNCTION public.validate_branch_invite_code(invite_code TEXT)
RETURNS TABLE (
    invite_code_id UUID,
    branch_id UUID,
    branch_name TEXT,
    organization_type TEXT,
    address TEXT,
    contact_email TEXT,
    contact_phone TEXT,
    description TEXT,
    code TEXT,
    status TEXT,
    is_valid BOOLEAN,
    form_fields JSONB
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_code TEXT := UPPER(TRIM(COALESCE(invite_code, '')));
    r RECORD;
    v_status TEXT;
BEGIN
    IF auth.uid() IS NULL OR length(v_code) < 4 THEN
        RETURN;
    END IF;

    SELECT bic.id, bic.branch_id, bic.code, bic.is_revoked, bic.expires_at, bic.max_uses,
           bic.used_count, bic.allowed_roles, b.name, b.address, b.contact_email, b.contact_phone,
           b.description, o.organization_type, c.fields
    INTO r
    FROM public.branch_invite_codes bic
    JOIN public.branches b ON b.id = bic.branch_id
    LEFT JOIN public.organizations o ON o.id = b.organization_id
    LEFT JOIN public.branch_id_form_configs c ON c.branch_id = b.id
    WHERE UPPER(TRIM(bic.code)) = v_code
    LIMIT 1;

    IF r.id IS NULL THEN
        RETURN;
    END IF;

    v_status := CASE
        WHEN r.is_revoked THEN 'revoked'
        WHEN r.expires_at IS NOT NULL AND r.expires_at <= timezone('utc', now()) THEN 'expired'
        WHEN r.max_uses IS NOT NULL AND r.used_count >= r.max_uses THEN 'exhausted'
        WHEN NOT ('member' = ANY (r.allowed_roles)) THEN 'invalid_role'
        ELSE 'valid'
    END;

    IF v_status <> 'valid' THEN
        -- Do not disclose branch details for unusable codes.
        RETURN QUERY SELECT r.id, NULL::UUID, NULL::TEXT, NULL::TEXT, NULL::TEXT, NULL::TEXT,
                            NULL::TEXT, NULL::TEXT, r.code, v_status, FALSE, NULL::JSONB;
        RETURN;
    END IF;

    RETURN QUERY SELECT r.id, r.branch_id, r.name, r.organization_type, r.address, r.contact_email,
                        r.contact_phone, r.description, r.code, v_status, TRUE,
                        COALESCE(r.fields, public.default_id_form_fields());
END;
$$;
REVOKE ALL ON FUNCTION public.validate_branch_invite_code(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.validate_branch_invite_code(TEXT) TO authenticated;

-- ----------------------------------------------------------------------------
-- 10. RPC: submit_membership_request
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.submit_membership_request(
    p_invite_code TEXT,
    p_submitted_data JSONB DEFAULT '{}'::jsonb,
    p_photo_path TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_invite RECORD;
    v_request public.branch_membership_requests%ROWTYPE;
    v_data JSONB := COALESCE(p_submitted_data, '{}'::jsonb);
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'You must be signed in to request membership.' USING ERRCODE = '42501';
    END IF;
    IF jsonb_typeof(v_data) <> 'object' OR length(v_data::TEXT) > 20000 THEN
        RAISE EXCEPTION 'Submitted form data is invalid or too large.' USING ERRCODE = '22023';
    END IF;
    IF p_photo_path IS NOT NULL AND split_part(p_photo_path, '/', 1) <> v_uid::TEXT THEN
        RAISE EXCEPTION 'Photo must be uploaded to your own folder.' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_invite FROM public.validate_branch_invite_code(p_invite_code) LIMIT 1;
    IF v_invite.invite_code_id IS NULL THEN
        RAISE EXCEPTION 'Invalid invitation code.' USING ERRCODE = 'P0002';
    END IF;
    IF NOT v_invite.is_valid THEN
        RAISE EXCEPTION 'This invitation code is %.', v_invite.status USING ERRCODE = '22023';
    END IF;

    IF EXISTS (SELECT 1 FROM public.user_branch_assignments
               WHERE user_id = v_uid AND branch_id = v_invite.branch_id AND is_active) THEN
        RAISE EXCEPTION 'You are already a member of this branch.' USING ERRCODE = '23505';
    END IF;

    -- Resubmitting while pending (or after the manager asked for more
    -- information) updates the existing request and returns it to review.
    UPDATE public.branch_membership_requests
    SET submitted_data = v_data,
        photo_url = COALESCE(p_photo_path, photo_url),
        status = 'pending',
        created_at = CASE WHEN status = 'needs_information' THEN timezone('utc', now()) ELSE created_at END
    WHERE id = (SELECT id FROM public.branch_membership_requests
                WHERE user_id = v_uid AND branch_id = v_invite.branch_id
                  AND status IN ('pending', 'needs_information')
                ORDER BY created_at DESC LIMIT 1)
    RETURNING * INTO v_request;

    IF v_request.id IS NULL THEN
        INSERT INTO public.branch_membership_requests
            (branch_id, user_id, invite_code_id, requested_role, status, submitted_data, photo_url)
        VALUES (v_invite.branch_id, v_uid, v_invite.invite_code_id, 'member', 'pending', v_data, p_photo_path)
        RETURNING * INTO v_request;
    END IF;

    -- Fill blank profile fields from the form so managers see real details.
    UPDATE public.profiles p SET
        full_name = COALESCE(NULLIF(TRIM(v_data->>'full_name'), ''), p.full_name),
        phone_number = COALESCE(p.phone_number, NULLIF(TRIM(v_data->>'phone'), '')),
        identifier_code = COALESCE(p.identifier_code, NULLIF(TRIM(v_data->>'student_id'), '')),
        avatar_url = COALESCE(p_photo_path, p.avatar_url)
    WHERE p.id = v_uid;

    RETURN jsonb_build_object(
        'id', v_request.id,
        'branch_id', v_request.branch_id,
        'branch_name', v_invite.branch_name,
        'status', v_request.status,
        'invite_code_id', v_request.invite_code_id
    );
END;
$$;
REVOKE ALL ON FUNCTION public.submit_membership_request(TEXT, JSONB, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_membership_request(TEXT, JSONB, TEXT) TO authenticated;

-- ----------------------------------------------------------------------------
-- 11. RPC: review_membership_request  (manager approves/rejects)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.review_membership_request(
    p_request_id UUID,
    p_decision TEXT,
    p_reason TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_req public.branch_membership_requests%ROWTYPE;
    v_branch_name TEXT;
    v_email TEXT;
    v_name TEXT;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'You must be signed in.' USING ERRCODE = '42501';
    END IF;
    IF p_decision NOT IN ('approved', 'rejected', 'needs_information') THEN
        RAISE EXCEPTION 'Decision must be approved, rejected or needs_information.' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO v_req FROM public.branch_membership_requests WHERE id = p_request_id FOR UPDATE;
    IF v_req.id IS NULL THEN
        RAISE EXCEPTION 'Membership request not found.' USING ERRCODE = 'P0002';
    END IF;
    IF NOT public.is_branch_manager(v_req.branch_id) THEN
        RAISE EXCEPTION 'Only a manager of this branch can review this request.' USING ERRCODE = '42501';
    END IF;
    IF v_req.user_id = v_uid THEN
        RAISE EXCEPTION 'You cannot review your own request.' USING ERRCODE = '42501';
    END IF;
    IF v_req.status NOT IN ('pending', 'needs_information') THEN
        RAISE EXCEPTION 'This request has already been %.', v_req.status USING ERRCODE = '22023';
    END IF;

    UPDATE public.branch_membership_requests
    SET status = p_decision,
        decision_reason = NULLIF(TRIM(p_reason), ''),
        reviewed_by = v_uid,
        reviewed_at = timezone('utc', now())
    WHERE id = p_request_id;

    SELECT name INTO v_branch_name FROM public.branches WHERE id = v_req.branch_id;
    SELECT email, full_name INTO v_email, v_name FROM public.profiles WHERE id = v_req.user_id;

    INSERT INTO public.notifications (user_id, category, title, body, data_payload)
    VALUES (
        v_req.user_id, 'request',
        CASE p_decision WHEN 'approved' THEN 'Membership approved'
                        WHEN 'rejected' THEN 'Membership not approved'
                        ELSE 'More information needed' END,
        CASE p_decision WHEN 'approved' THEN 'Welcome to ' || v_branch_name || '! You can now check in.'
                        WHEN 'rejected' THEN 'Your request to join ' || v_branch_name || ' was not approved.'
                        ELSE v_branch_name || ' needs more information about your request.' END
            || COALESCE(' Note: ' || NULLIF(TRIM(p_reason), ''), ''),
        jsonb_build_object('request_id', v_req.id, 'branch_id', v_req.branch_id, 'status', p_decision)
    );

    INSERT INTO public.audit_logs (actor_id, branch_id, action, target_entity, target_id, changes)
    VALUES (v_uid, v_req.branch_id, 'membership.' || p_decision, 'branch_membership_requests', v_req.id,
            jsonb_build_object('applicant', v_req.user_id, 'reason', p_reason));

    RETURN jsonb_build_object(
        'id', v_req.id,
        'status', p_decision,
        'branch_id', v_req.branch_id,
        'branch_name', v_branch_name,
        'applicant_id', v_req.user_id,
        'applicant_email', v_email,
        'applicant_name', v_name
    );
END;
$$;
REVOKE ALL ON FUNCTION public.review_membership_request(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_membership_request(UUID, TEXT, TEXT) TO authenticated;

-- ----------------------------------------------------------------------------
-- 12. RPC: record_attendance  (server-side verification & timestamps)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.haversine_meters(lat1 DOUBLE PRECISION, lon1 DOUBLE PRECISION,
                                                   lat2 DOUBLE PRECISION, lon2 DOUBLE PRECISION)
RETURNS DOUBLE PRECISION
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT 2 * 6371000 * asin(sqrt(
        power(sin(radians(lat2 - lat1) / 2), 2)
        + cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians(lon2 - lon1) / 2), 2)
    ));
$$;

CREATE OR REPLACE FUNCTION public.record_attendance(
    p_action TEXT,
    p_branch_id UUID DEFAULT NULL,
    p_latitude DOUBLE PRECISION DEFAULT NULL,
    p_longitude DOUBLE PRECISION DEFAULT NULL,
    p_accuracy_meters DOUBLE PRECISION DEFAULT NULL,
    p_biometric_verified BOOLEAN DEFAULT NULL,
    p_client_metadata JSONB DEFAULT '{}'::jsonb
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_now TIMESTAMPTZ := timezone('utc', now());
    v_branch public.branches%ROWTYPE;
    v_session public.schedule_sessions%ROWTYPE;
    v_record public.attendance_records%ROWTYPE;
    v_day_start TIMESTAMPTZ;
    v_distance DOUBLE PRECISION;
    v_gps TEXT := 'unavailable';
    v_bio TEXT := 'unavailable';
    v_overall TEXT;
    v_status TEXT;
    v_meta JSONB := COALESCE(p_client_metadata, '{}'::jsonb);
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'You must be signed in to record attendance.' USING ERRCODE = '42501';
    END IF;
    IF p_action NOT IN ('check_in', 'check_out') THEN
        RAISE EXCEPTION 'Action must be check_in or check_out.' USING ERRCODE = '22023';
    END IF;

    -- Resolve the branch: explicit (must be a member) or the caller's active one.
    IF p_branch_id IS NOT NULL THEN
        IF NOT public.is_branch_member(p_branch_id) THEN
            RAISE EXCEPTION 'You are not an active member of this branch.' USING ERRCODE = '42501';
        END IF;
        SELECT * INTO v_branch FROM public.branches WHERE id = p_branch_id;
    ELSE
        SELECT b.* INTO v_branch
        FROM public.user_branch_assignments uba JOIN public.branches b ON b.id = uba.branch_id
        WHERE uba.user_id = v_uid AND uba.is_active
        ORDER BY (uba.role = 'member') DESC, uba.created_at DESC
        LIMIT 1;
    END IF;
    IF v_branch.id IS NULL THEN
        RAISE EXCEPTION 'You do not belong to an active branch yet.' USING ERRCODE = 'P0002';
    END IF;

    IF EXISTS (SELECT 1 FROM public.profiles WHERE id = v_uid AND account_status = 'suspended') THEN
        RAISE EXCEPTION 'Your account is suspended. Contact your branch manager.' USING ERRCODE = '42501';
    END IF;

    -- Evaluate verification factors on the server.
    IF p_biometric_verified IS TRUE THEN v_bio := 'passed';
    ELSIF p_biometric_verified IS FALSE THEN v_bio := 'failed';
    END IF;

    IF v_branch.latitude IS NOT NULL AND v_branch.longitude IS NOT NULL
       AND p_latitude IS NOT NULL AND p_longitude IS NOT NULL THEN
        IF p_latitude NOT BETWEEN -90 AND 90 OR p_longitude NOT BETWEEN -180 AND 180 THEN
            RAISE EXCEPTION 'Invalid coordinates.' USING ERRCODE = '22023';
        END IF;
        v_distance := public.haversine_meters(p_latitude, p_longitude, v_branch.latitude, v_branch.longitude);
        IF v_distance <= v_branch.geofence_radius_meters THEN
            v_gps := 'passed';
        ELSIF COALESCE(p_accuracy_meters, 0) > 50
              AND v_distance - p_accuracy_meters <= v_branch.geofence_radius_meters THEN
            v_gps := 'needs_review';
        ELSE
            v_gps := 'failed';
        END IF;
    ELSIF v_branch.latitude IS NOT NULL AND v_branch.longitude IS NOT NULL THEN
        v_gps := 'failed'; -- geofence configured but no location supplied
    END IF;

    v_overall := CASE
        WHEN v_gps = 'failed' OR v_bio = 'failed' THEN 'failed'
        WHEN v_gps = 'needs_review' OR v_bio = 'needs_review' THEN 'needs_review'
        WHEN v_gps = 'passed' OR v_bio = 'passed' THEN 'passed'
        ELSE 'needs_review'
    END;

    IF v_overall = 'failed' THEN
        INSERT INTO public.verification_logs (attendance_record_id, user_id, verification_factor, result,
                                              evidence_summary, failure_reason)
        VALUES
          (NULL, v_uid, 'gps', v_gps,
           jsonb_build_object('branch_id', v_branch.id, 'action', p_action, 'distance_m', round(v_distance::NUMERIC, 1),
                              'accuracy_m', p_accuracy_meters, 'radius_m', v_branch.geofence_radius_meters),
           CASE WHEN v_gps = 'failed' THEN 'Outside branch geofence or location unavailable' END),
          (NULL, v_uid, 'biometric', v_bio, jsonb_build_object('branch_id', v_branch.id, 'action', p_action),
           CASE WHEN v_bio = 'failed' THEN 'Biometric check failed on device' END);
        RETURN jsonb_build_object(
            'success', FALSE, 'action', p_action, 'overall', v_overall,
            'gps', v_gps, 'biometric', v_bio, 'distance_m', round(v_distance::NUMERIC, 1),
            'radius_m', v_branch.geofence_radius_meters, 'branch_name', v_branch.name,
            'message', CASE WHEN v_gps = 'failed' THEN 'You appear to be outside the branch area.'
                            ELSE 'Biometric verification failed.' END
        );
    END IF;

    IF p_action = 'check_in' THEN
        -- Prefer a scheduled session whose check-in window is open now.
        SELECT * INTO v_session FROM public.schedule_sessions s
        WHERE s.branch_id = v_branch.id AND NOT s.is_auto_daily AND s.status <> 'cancelled'
          AND v_now BETWEEN s.start_time - make_interval(mins => s.check_in_window_minutes_before) AND s.end_time
        ORDER BY s.start_time LIMIT 1;

        IF v_session.id IS NULL THEN
            v_day_start := (date_trunc('day', v_now AT TIME ZONE v_branch.timezone)) AT TIME ZONE v_branch.timezone;
            INSERT INTO public.schedule_sessions (branch_id, title, start_time, end_time,
                                                  check_in_window_minutes_before, check_in_window_minutes_after,
                                                  status, is_auto_daily)
            VALUES (v_branch.id, 'Daily Attendance', v_day_start, v_day_start + INTERVAL '1 day', 0, 1440,
                    'in_progress', TRUE)
            ON CONFLICT (branch_id, start_time) WHERE is_auto_daily DO NOTHING;
            SELECT * INTO v_session FROM public.schedule_sessions
            WHERE branch_id = v_branch.id AND is_auto_daily AND start_time = v_day_start;
        END IF;

        SELECT * INTO v_record FROM public.attendance_records
        WHERE session_id = v_session.id AND user_id = v_uid;
        IF v_record.id IS NOT NULL AND v_record.check_in_time IS NOT NULL THEN
            RETURN jsonb_build_object(
                'success', TRUE, 'already_recorded', TRUE, 'action', p_action,
                'record_id', v_record.id, 'status', v_record.status,
                'overall', v_record.overall_verification_status,
                'check_in_time', v_record.check_in_time, 'check_out_time', v_record.check_out_time,
                'session_title', v_session.title, 'branch_name', v_branch.name,
                'message', 'You have already checked in for this session.'
            );
        END IF;

        v_status := CASE
            WHEN v_overall = 'needs_review' THEN 'needs_review'
            WHEN NOT v_session.is_auto_daily
                 AND v_now > v_session.start_time + make_interval(mins => v_session.check_in_window_minutes_after)
                THEN 'late'
            ELSE 'present'
        END;

        INSERT INTO public.attendance_records (branch_id, session_id, user_id, check_in_time, status,
                                               overall_verification_status)
        VALUES (v_branch.id, v_session.id, v_uid, v_now, v_status, v_overall)
        RETURNING * INTO v_record;
    ELSE
        SELECT * INTO v_record FROM public.attendance_records
        WHERE user_id = v_uid AND branch_id = v_branch.id
          AND check_in_time IS NOT NULL AND check_out_time IS NULL
          AND check_in_time > v_now - INTERVAL '24 hours'
        ORDER BY check_in_time DESC LIMIT 1;
        IF v_record.id IS NULL THEN
            RAISE EXCEPTION 'No open check-in found to check out from.' USING ERRCODE = 'P0002';
        END IF;
        UPDATE public.attendance_records
        SET check_out_time = v_now,
            duration_seconds = EXTRACT(EPOCH FROM (v_now - v_record.check_in_time))::INT
        WHERE id = v_record.id
        RETURNING * INTO v_record;
        SELECT * INTO v_session FROM public.schedule_sessions WHERE id = v_record.session_id;
    END IF;

    INSERT INTO public.attendance_events (attendance_record_id, event_type, event_timestamp, client_metadata)
    VALUES (v_record.id, CASE p_action WHEN 'check_in' THEN 'check_in_confirmed' ELSE 'check_out_confirmed' END,
            v_now, v_meta || jsonb_build_object('gps', v_gps, 'biometric', v_bio));

    INSERT INTO public.verification_logs (attendance_record_id, user_id, verification_factor, result, evidence_summary)
    VALUES
      (v_record.id, v_uid, 'gps', v_gps,
       jsonb_build_object('action', p_action, 'distance_m', round(v_distance::NUMERIC, 1),
                          'accuracy_m', p_accuracy_meters, 'radius_m', v_branch.geofence_radius_meters)),
      (v_record.id, v_uid, 'biometric', v_bio, jsonb_build_object('action', p_action));

    RETURN jsonb_build_object(
        'success', TRUE, 'already_recorded', FALSE, 'action', p_action,
        'record_id', v_record.id, 'status', v_record.status, 'overall', v_overall,
        'gps', v_gps, 'biometric', v_bio, 'distance_m', round(v_distance::NUMERIC, 1),
        'radius_m', v_branch.geofence_radius_meters,
        'check_in_time', v_record.check_in_time, 'check_out_time', v_record.check_out_time,
        'duration_seconds', v_record.duration_seconds,
        'session_title', v_session.title, 'branch_name', v_branch.name
    );
END;
$$;
REVOKE ALL ON FUNCTION public.haversine_meters(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION) FROM anon;
REVOKE ALL ON FUNCTION public.record_attendance(TEXT, UUID, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, BOOLEAN, JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_attendance(TEXT, UUID, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, BOOLEAN, JSONB) TO authenticated;

-- ----------------------------------------------------------------------------
-- 13. Storage: private id-documents bucket, images only, 5 MB
-- ----------------------------------------------------------------------------
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('id-documents', 'id-documents', FALSE, 5242880, ARRAY['image/jpeg', 'image/png', 'image/webp'])
ON CONFLICT (id) DO UPDATE
SET public = FALSE,
    file_size_limit = EXCLUDED.file_size_limit,
    allowed_mime_types = EXCLUDED.allowed_mime_types;

DROP POLICY IF EXISTS "Users can upload own identity photos" ON storage.objects;
DROP POLICY IF EXISTS "Users can view own identity photos" ON storage.objects;
DROP POLICY IF EXISTS "Users can update own identity photos" ON storage.objects;
DROP POLICY IF EXISTS "Users can delete own identity photos" ON storage.objects;
DROP POLICY IF EXISTS "Managers can view branch applicant identity photos" ON storage.objects;

CREATE POLICY "Users can upload own identity photos" ON storage.objects FOR INSERT TO authenticated
    WITH CHECK (bucket_id = 'id-documents' AND (storage.foldername(name))[1] = auth.uid()::TEXT);
CREATE POLICY "Users can view own identity photos" ON storage.objects FOR SELECT TO authenticated
    USING (bucket_id = 'id-documents' AND (storage.foldername(name))[1] = auth.uid()::TEXT);
CREATE POLICY "Users can update own identity photos" ON storage.objects FOR UPDATE TO authenticated
    USING (bucket_id = 'id-documents' AND (storage.foldername(name))[1] = auth.uid()::TEXT)
    WITH CHECK (bucket_id = 'id-documents' AND (storage.foldername(name))[1] = auth.uid()::TEXT);
CREATE POLICY "Users can delete own identity photos" ON storage.objects FOR DELETE TO authenticated
    USING (bucket_id = 'id-documents' AND (storage.foldername(name))[1] = auth.uid()::TEXT);
CREATE POLICY "Managers can view branch applicant identity photos" ON storage.objects FOR SELECT TO authenticated
    USING (
        bucket_id = 'id-documents'
        AND CASE
                WHEN (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
                THEN public.manages_user(((storage.foldername(name))[1])::UUID)
                ELSE FALSE
            END
    );

COMMIT;

NOTIFY pgrst, 'reload schema';
