-- =============================================================================
-- 00019  Live updates, notifications for every branch activity, scheduled
--        verification sessions, fast digital-ID lookup, voice notes in
--        personal messages, profile privacy, notification settings, logo size.
-- -----------------------------------------------------------------------------
-- Requires 00018. Safe to run more than once.
-- Additive: new tables, columns, functions, triggers and policies. No user
-- row is deleted. The only rows ever deleted are this migration's own change
-- feed entries once they are two days old.
-- =============================================================================

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Notification helpers
-- ---------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_notifications_collapse
    ON public.notifications (user_id, (data_payload->>'collapse_key')) WHERE NOT is_read;

-- Everyone in a branch: active members plus the branch owner.
CREATE OR REPLACE FUNCTION public.branch_audience(p_branch_id UUID)
RETURNS UUID[]
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
    SELECT COALESCE(array_agg(DISTINCT x.u), ARRAY[]::UUID[])
    FROM (
        SELECT uba.user_id AS u FROM public.user_branch_assignments uba
        WHERE uba.branch_id = p_branch_id AND uba.is_active
        UNION
        SELECT b.created_by FROM public.branches b WHERE b.id = p_branch_id AND b.created_by IS NOT NULL
    ) x;
$$;

-- Creates one notification per user. With a collapse key, a user who still has
-- an unread notification with that key gets it updated (and pushed again,
-- replacing the old one on the phone) instead of a second one.
CREATE OR REPLACE FUNCTION public.notify_users(
    p_users UUID[], p_category TEXT, p_title TEXT, p_body TEXT,
    p_payload JSONB DEFAULT '{}'::jsonb, p_collapse_key TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_payload JSONB := COALESCE(p_payload, '{}'::jsonb)
        || CASE WHEN p_collapse_key IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('collapse_key', p_collapse_key) END;
BEGIN
    IF p_users IS NULL OR cardinality(p_users) = 0 THEN RETURN; END IF;
    IF p_collapse_key IS NOT NULL THEN
        UPDATE public.notifications n
        SET title = LEFT(p_title, 200), body = LEFT(COALESCE(p_body, ''), 300), data_payload = v_payload,
            created_at = now(), push_sent_at = NULL
        WHERE n.user_id = ANY (p_users) AND NOT n.is_read AND n.data_payload->>'collapse_key' = p_collapse_key;
    END IF;
    INSERT INTO public.notifications (user_id, category, title, body, data_payload)
    SELECT x.u, p_category, LEFT(p_title, 200), LEFT(COALESCE(p_body, ''), 300), v_payload
    FROM (SELECT DISTINCT unnest(p_users) AS u) x
    WHERE x.u IS NOT NULL
      AND (p_collapse_key IS NULL OR NOT EXISTS (
            SELECT 1 FROM public.notifications n
            WHERE n.user_id = x.u AND NOT n.is_read AND n.data_payload->>'collapse_key' = p_collapse_key));
END;
$$;

REVOKE ALL ON FUNCTION public.branch_audience(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.notify_users(UUID[], TEXT, TEXT, TEXT, JSONB, TEXT) FROM PUBLIC, anon, authenticated;

-- Date and time in the branch's own time zone, for notification text.
CREATE OR REPLACE FUNCTION public.branch_time_text(p_branch_id UUID, p_at TIMESTAMPTZ)
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
    SELECT to_char(p_at AT TIME ZONE COALESCE(b.timezone, 'UTC'), 'Dy DD Mon, HH24:MI') || ' (' || COALESCE(b.timezone, 'UTC') || ')'
    FROM public.branches b WHERE b.id = p_branch_id;
$$;
REVOKE ALL ON FUNCTION public.branch_time_text(UUID, TIMESTAMPTZ) FROM PUBLIC, anon;

-- ---------------------------------------------------------------------------
-- 2. Notification settings (the app's own switches)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.notification_settings (
    user_id UUID PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
    push_enabled BOOLEAN NOT NULL DEFAULT TRUE,
    muted_categories TEXT[] NOT NULL DEFAULT '{}',
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT notification_settings_categories CHECK (
        muted_categories <@ ARRAY['attendance', 'request', 'system', 'announcement', 'chat', 'message', 'role']::TEXT[])
);
ALTER TABLE public.notification_settings ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS notification_settings_own ON public.notification_settings;
CREATE POLICY notification_settings_own ON public.notification_settings FOR ALL TO authenticated
    USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());
REVOKE ALL ON public.notification_settings FROM anon;
GRANT SELECT, INSERT, UPDATE ON public.notification_settings TO authenticated;
GRANT ALL ON public.notification_settings TO service_role;

-- Same as 00018, but a person who turned push off (or muted the category) is
-- returned without device tokens: the notification stays in the app only.
CREATE OR REPLACE FUNCTION public.claim_push_notifications(
    p_limit INTEGER DEFAULT 100,
    p_max_age INTERVAL DEFAULT INTERVAL '15 minutes'
)
RETURNS TABLE (
    notification_id UUID,
    recipient_id UUID,
    kind TEXT,
    push_title TEXT,
    push_body TEXT,
    payload JSONB,
    tokens TEXT[]
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    RETURN QUERY
    WITH picked AS (
        SELECT n.id
        FROM public.notifications n
        WHERE n.push_sent_at IS NULL
          AND n.created_at > now() - p_max_age
        ORDER BY n.created_at
        LIMIT greatest(1, least(coalesce(p_limit, 100), 500))
        FOR UPDATE SKIP LOCKED
    ), marked AS (
        UPDATE public.notifications n
        SET push_sent_at = now()
        FROM picked
        WHERE n.id = picked.id
        RETURNING n.id, n.user_id, n.category, n.title, n.body, n.data_payload
    )
    SELECT m.id, m.user_id, m.category, m.title, m.body, coalesce(m.data_payload, '{}'::jsonb),
           CASE WHEN EXISTS (SELECT 1 FROM public.notification_settings s
                             WHERE s.user_id = m.user_id
                               AND (NOT s.push_enabled OR m.category = ANY (s.muted_categories)))
                THEN ARRAY[]::TEXT[]
                ELSE coalesce((SELECT array_agg(t.token ORDER BY t.updated_at DESC)
                               FROM public.push_tokens t WHERE t.user_id = m.user_id), ARRAY[]::TEXT[])
           END
    FROM marked m;
END;
$$;
REVOKE ALL ON FUNCTION public.claim_push_notifications(INTEGER, INTERVAL) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_push_notifications(INTEGER, INTERVAL) TO service_role;

-- ---------------------------------------------------------------------------
-- 3. Voice notes: chat and personal messages
-- ---------------------------------------------------------------------------
ALTER TABLE public.chat_messages ADD COLUMN IF NOT EXISTS voice_duration_ms INTEGER;
ALTER TABLE public.direct_messages
    ADD COLUMN IF NOT EXISTS attachment_path TEXT,
    ADD COLUMN IF NOT EXISTS attachment_name TEXT,
    ADD COLUMN IF NOT EXISTS attachment_mime TEXT,
    ADD COLUMN IF NOT EXISTS attachment_size BIGINT,
    ADD COLUMN IF NOT EXISTS voice_duration_ms INTEGER,
    ADD COLUMN IF NOT EXISTS deleted_for_everyone BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS deleted_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMPTZ;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chat_messages_voice_duration') THEN
        ALTER TABLE public.chat_messages ADD CONSTRAINT chat_messages_voice_duration
            CHECK (voice_duration_ms IS NULL OR voice_duration_ms BETWEEN 0 AND 900000);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'direct_messages_voice_duration') THEN
        ALTER TABLE public.direct_messages ADD CONSTRAINT direct_messages_voice_duration
            CHECK (voice_duration_ms IS NULL OR voice_duration_ms BETWEEN 0 AND 900000);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'direct_messages_attachment_size') THEN
        ALTER TABLE public.direct_messages ADD CONSTRAINT direct_messages_attachment_size
            CHECK (attachment_size IS NULL OR attachment_size BETWEEN 1 AND 26214400);
    END IF;
END $$;

-- A message may now be only a voice note / attachment (empty text).
ALTER TABLE public.direct_messages DROP CONSTRAINT IF EXISTS direct_messages_body;
ALTER TABLE public.direct_messages ADD CONSTRAINT direct_messages_body CHECK (
    char_length(body) <= 4000
    AND (deleted_for_everyone OR char_length(trim(body)) > 0 OR attachment_path IS NOT NULL));

DROP POLICY IF EXISTS dm_insert ON public.direct_messages;
CREATE POLICY dm_insert ON public.direct_messages FOR INSERT TO authenticated
    WITH CHECK (sender_id = auth.uid() AND read_at IS NULL AND NOT deleted_for_everyone
                AND public.user_in_branch(auth.uid(), branch_id)
                AND public.user_in_branch(recipient_id, branch_id)
                AND (public.user_manages_branch(auth.uid(), branch_id)
                     OR public.user_manages_branch(recipient_id, branch_id))
                AND (attachment_path IS NULL OR (
                     split_part(attachment_path, '/', 1) = branch_id::text
                     AND split_part(attachment_path, '/', 2) = auth.uid()::text
                     AND split_part(attachment_path, '/', 3) = recipient_id::text)));

-- Recipients may only set read_at; deleting for everyone goes through
-- delete_direct_message(), which sets kivora.dm_delete for its own update.
CREATE OR REPLACE FUNCTION public.check_direct_message_update()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
    IF current_setting('kivora.dm_delete', true) = 'on' THEN
        RETURN NEW;
    END IF;
    IF NEW.body IS DISTINCT FROM OLD.body OR NEW.sender_id IS DISTINCT FROM OLD.sender_id
       OR NEW.recipient_id IS DISTINCT FROM OLD.recipient_id OR NEW.branch_id IS DISTINCT FROM OLD.branch_id
       OR NEW.created_at IS DISTINCT FROM OLD.created_at
       OR NEW.attachment_path IS DISTINCT FROM OLD.attachment_path
       OR NEW.deleted_for_everyone IS DISTINCT FROM OLD.deleted_for_everyone THEN
        RAISE EXCEPTION 'Messages cannot be edited.' USING ERRCODE = '42501';
    END IF;
    IF OLD.read_at IS NOT NULL THEN NEW.read_at := OLD.read_at; END IF;
    RETURN NEW;
END;
$$;

CREATE TABLE IF NOT EXISTS public.direct_message_hidden (
    user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    message_id UUID NOT NULL REFERENCES public.direct_messages(id) ON DELETE CASCADE,
    hidden_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, message_id)
);
ALTER TABLE public.direct_message_hidden ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS dm_hidden_own ON public.direct_message_hidden;
CREATE POLICY dm_hidden_own ON public.direct_message_hidden FOR SELECT TO authenticated
    USING (user_id = auth.uid());
REVOKE ALL ON public.direct_message_hidden FROM anon, authenticated;
GRANT SELECT ON public.direct_message_hidden TO authenticated;

-- Delete for me (hides it from me only) or for everyone (sender, or an admin
-- of the branch). Returns the stored file to remove, if any.
CREATE OR REPLACE FUNCTION public.delete_direct_message(p_message_id UUID, p_for_everyone BOOLEAN DEFAULT FALSE)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_msg public.direct_messages%ROWTYPE;
    v_uid UUID := auth.uid();
BEGIN
    SELECT * INTO v_msg FROM public.direct_messages WHERE id = p_message_id;
    IF v_msg.id IS NULL OR v_uid IS NULL OR v_uid NOT IN (v_msg.sender_id, v_msg.recipient_id) THEN
        RAISE EXCEPTION 'Message not found.' USING ERRCODE = 'P0002';
    END IF;
    IF NOT p_for_everyone THEN
        INSERT INTO public.direct_message_hidden (user_id, message_id) VALUES (v_uid, p_message_id)
        ON CONFLICT DO NOTHING;
        RETURN NULL;
    END IF;
    IF v_msg.sender_id <> v_uid AND NOT public.user_manages_branch(v_uid, v_msg.branch_id) THEN
        RAISE EXCEPTION 'You cannot delete this message for everyone.' USING ERRCODE = '42501';
    END IF;
    PERFORM set_config('kivora.dm_delete', 'on', true);
    UPDATE public.direct_messages
    SET deleted_for_everyone = TRUE, deleted_by = v_uid, deleted_at = now(), body = '',
        attachment_path = NULL, attachment_name = NULL, attachment_mime = NULL, attachment_size = NULL,
        voice_duration_ms = NULL
    WHERE id = p_message_id;
    PERFORM set_config('kivora.dm_delete', 'off', true);
    RETURN v_msg.attachment_path;
END;
$$;
REVOKE ALL ON FUNCTION public.delete_direct_message(UUID, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delete_direct_message(UUID, BOOLEAN) TO authenticated;

CREATE OR REPLACE FUNCTION public.handle_direct_message_notify()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE v_sender TEXT;
BEGIN
    SELECT full_name INTO v_sender FROM public.profiles WHERE id = NEW.sender_id;
    INSERT INTO public.notifications (user_id, category, title, body, data_payload)
    VALUES (NEW.recipient_id, 'message', 'New message from ' || COALESCE(v_sender, 'a member'),
            LEFT(COALESCE(NULLIF(NEW.body, ''),
                          CASE WHEN NEW.voice_duration_ms IS NOT NULL THEN 'Voice note' END,
                          NEW.attachment_name, 'Attachment'), 300),
            jsonb_build_object('branch_id', NEW.branch_id, 'sender_id', NEW.sender_id, 'message_id', NEW.id,
                               'route', '/messages/' || NEW.sender_id::text));
    RETURN NEW;
END;
$$;

-- Private storage for personal-message files: <branch>/<sender>/<recipient>/<file>.
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('dm-attachments', 'dm-attachments', FALSE, 26214400, NULL)
ON CONFLICT (id) DO UPDATE SET public = FALSE, file_size_limit = EXCLUDED.file_size_limit;

DROP POLICY IF EXISTS "DM attachments upload" ON storage.objects;
DROP POLICY IF EXISTS "DM attachments read" ON storage.objects;
DROP POLICY IF EXISTS "DM attachments delete" ON storage.objects;
CREATE POLICY "DM attachments upload" ON storage.objects FOR INSERT TO authenticated
    WITH CHECK (bucket_id = 'dm-attachments'
                AND split_part(name, '/', 2) = auth.uid()::text
                AND public.user_in_branch(auth.uid(), public.try_uuid(split_part(name, '/', 1)))
                AND public.user_in_branch(public.try_uuid(split_part(name, '/', 3)), public.try_uuid(split_part(name, '/', 1)))
                AND (public.user_manages_branch(auth.uid(), public.try_uuid(split_part(name, '/', 1)))
                     OR public.user_manages_branch(public.try_uuid(split_part(name, '/', 3)), public.try_uuid(split_part(name, '/', 1)))));
CREATE POLICY "DM attachments read" ON storage.objects FOR SELECT TO authenticated
    USING (bucket_id = 'dm-attachments'
           AND auth.uid()::text IN (split_part(name, '/', 2), split_part(name, '/', 3)));
CREATE POLICY "DM attachments delete" ON storage.objects FOR DELETE TO authenticated
    USING (bucket_id = 'dm-attachments'
           AND (split_part(name, '/', 2) = auth.uid()::text
                OR public.user_manages_branch(auth.uid(), public.try_uuid(split_part(name, '/', 1)))));

-- Conversation list: skip messages the viewer deleted for themself, and
-- describe voice notes and deleted messages instead of an empty preview.
CREATE OR REPLACE FUNCTION public.my_conversations(p_branch_id UUID)
RETURNS TABLE (other_user_id UUID, full_name TEXT, avatar_url TEXT, is_admin BOOLEAN,
               last_body TEXT, last_at TIMESTAMPTZ, last_from_me BOOLEAN, unread INT)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
    WITH mine AS (
        SELECT dm.*, CASE WHEN dm.sender_id = auth.uid() THEN dm.recipient_id ELSE dm.sender_id END AS other
        FROM public.direct_messages dm
        WHERE dm.branch_id = p_branch_id AND (dm.sender_id = auth.uid() OR dm.recipient_id = auth.uid())
          AND NOT EXISTS (SELECT 1 FROM public.direct_message_hidden h
                          WHERE h.message_id = dm.id AND h.user_id = auth.uid())
    ), last AS (
        SELECT DISTINCT ON (other) other,
               CASE WHEN deleted_for_everyone THEN 'Message deleted'
                    WHEN COALESCE(body, '') <> '' THEN body
                    WHEN voice_duration_ms IS NOT NULL THEN 'Voice note'
                    WHEN attachment_name IS NOT NULL THEN attachment_name
                    ELSE '' END AS body,
               created_at, sender_id = auth.uid() AS from_me
        FROM mine ORDER BY other, created_at DESC
    )
    SELECT l.other, p.full_name, p.avatar_url, public.user_manages_branch(l.other, p_branch_id),
           l.body, l.created_at, l.from_me,
           (SELECT count(*)::INT FROM mine m WHERE m.other = l.other AND m.recipient_id = auth.uid() AND m.read_at IS NULL)
    FROM last l JOIN public.profiles p ON p.id = l.other
    ORDER BY l.created_at DESC;
$$;
REVOKE ALL ON FUNCTION public.my_conversations(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_conversations(UUID) TO authenticated;

-- ---------------------------------------------------------------------------
-- 4. Notifications for branch activity
-- ---------------------------------------------------------------------------
-- Branch chat: everyone except the sender and people already notified by a
-- mention gets one "new messages" notification, kept up to date while unread.
CREATE OR REPLACE FUNCTION public.handle_chat_activity_notify()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_sender TEXT;
    v_users UUID[];
BEGIN
    IF NEW.mention_all THEN RETURN NEW; END IF; -- everyone already got the mention
    SELECT full_name INTO v_sender FROM public.profiles WHERE id = NEW.sender_id;
    SELECT COALESCE(array_agg(u), ARRAY[]::UUID[]) INTO v_users
    FROM unnest(public.branch_audience(NEW.branch_id)) u
    WHERE u <> NEW.sender_id AND NOT (u = ANY (NEW.mentions));
    PERFORM public.notify_users(
        v_users, 'chat', 'New messages in branch chat',
        COALESCE(v_sender, 'A member') || ': ' || COALESCE(NULLIF(NEW.body, ''),
            CASE WHEN NEW.voice_duration_ms IS NOT NULL THEN 'Voice note' END, NEW.attachment_name, 'Attachment'),
        jsonb_build_object('branch_id', NEW.branch_id, 'message_id', NEW.id, 'route', '/chat'),
        'chat:' || NEW.branch_id::text);
    RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_chat_activity_notify ON public.chat_messages;
CREATE TRIGGER trg_chat_activity_notify
    AFTER INSERT ON public.chat_messages
    FOR EACH ROW EXECUTE FUNCTION public.handle_chat_activity_notify();

-- A role's permissions changed: tell everyone holding the role (their app
-- reloads its permissions when a 'role' notification arrives).
CREATE OR REPLACE FUNCTION public.handle_role_permissions_notify()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_row public.role_permissions%ROWTYPE;
    v_role public.role_definitions%ROWTYPE;
    v_users UUID[];
BEGIN
    v_row := CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
    SELECT * INTO v_role FROM public.role_definitions WHERE id = v_row.role_id;
    IF v_role.id IS NULL OR v_role.branch_id IS NULL THEN RETURN NULL; END IF;
    SELECT COALESCE(array_agg(m.user_id), ARRAY[]::UUID[]) INTO v_users
    FROM public.branch_role_members m WHERE m.role_id = v_role.id;
    PERFORM public.notify_users(
        v_users, 'role', 'Your permissions changed',
        'The permissions of your role "' || v_role.name || '" were updated.',
        jsonb_build_object('role_id', v_role.id, 'branch_id', v_role.branch_id, 'change', 'permissions'),
        'role-perms:' || v_role.id::text);
    RETURN NULL;
END;
$$;
DROP TRIGGER IF EXISTS trg_role_permissions_notify ON public.role_permissions;
CREATE TRIGGER trg_role_permissions_notify
    AFTER INSERT OR DELETE ON public.role_permissions
    FOR EACH ROW EXECUTE FUNCTION public.handle_role_permissions_notify();

-- An admin changed someone's attendance record.
CREATE OR REPLACE FUNCTION public.handle_attendance_change_notify()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE v_title TEXT;
BEGIN
    IF auth.uid() IS NULL OR auth.uid() = NEW.user_id THEN RETURN NEW; END IF;
    IF NEW.status IS NOT DISTINCT FROM OLD.status
       AND NEW.overall_verification_status IS NOT DISTINCT FROM OLD.overall_verification_status THEN
        RETURN NEW;
    END IF;
    SELECT title INTO v_title FROM public.schedule_sessions WHERE id = NEW.session_id;
    PERFORM public.notify_users(
        ARRAY[NEW.user_id], 'attendance', 'Attendance updated',
        'Your attendance for "' || COALESCE(v_title, 'a session') || '" is now ' || replace(NEW.status, '_', ' ')
            || ' (verification ' || replace(NEW.overall_verification_status, '_', ' ') || ').',
        jsonb_build_object('branch_id', NEW.branch_id, 'record_id', NEW.id, 'route', '/member/attendance/history'));
    RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_attendance_change_notify ON public.attendance_records;
CREATE TRIGGER trg_attendance_change_notify
    AFTER UPDATE ON public.attendance_records
    FOR EACH ROW EXECUTE FUNCTION public.handle_attendance_change_notify();

-- Scheduled sessions changed (verification sessions notify their own people).
CREATE OR REPLACE FUNCTION public.handle_schedule_change_notify()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_row public.schedule_sessions%ROWTYPE;
    v_body TEXT;
BEGIN
    v_row := CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
    IF auth.uid() IS NULL OR v_row.is_auto_daily OR v_row.session_kind = 'verification' THEN RETURN NULL; END IF;
    IF TG_OP = 'UPDATE' AND NEW.title IS NOT DISTINCT FROM OLD.title AND NEW.start_time = OLD.start_time
       AND NEW.end_time = OLD.end_time AND NEW.status = OLD.status THEN
        RETURN NULL;
    END IF;
    v_body := CASE
        WHEN TG_OP = 'INSERT' THEN 'New session: '
        WHEN TG_OP = 'DELETE' OR v_row.status = 'cancelled' THEN 'Cancelled: '
        ELSE 'Changed: ' END
        || v_row.title || ', ' || public.branch_time_text(v_row.branch_id, v_row.start_time);
    PERFORM public.notify_users(
        array_remove(public.branch_audience(v_row.branch_id), auth.uid()), 'attendance', 'Schedule updated', v_body,
        jsonb_build_object('branch_id', v_row.branch_id, 'session_id', v_row.id, 'route', '/member/schedule'),
        'schedule:' || v_row.branch_id::text);
    RETURN NULL;
END;
$$;

-- Timetable changed.
CREATE OR REPLACE FUNCTION public.handle_timetable_change_notify()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE v_branch UUID;
BEGIN
    v_branch := CASE WHEN TG_OP = 'DELETE' THEN OLD.branch_id ELSE NEW.branch_id END;
    IF auth.uid() IS NULL THEN RETURN NULL; END IF;
    PERFORM public.notify_users(
        array_remove(public.branch_audience(v_branch), auth.uid()), 'system', 'Timetable updated',
        'The branch timetable has changed. Open it to see the latest version.',
        jsonb_build_object('branch_id', v_branch, 'route', '/member/timetable'),
        'timetable:' || v_branch::text);
    RETURN NULL;
END;
$$;
DROP TRIGGER IF EXISTS trg_timetable_change_notify ON public.timetable_entries;
CREATE TRIGGER trg_timetable_change_notify
    AFTER INSERT OR UPDATE OR DELETE ON public.timetable_entries
    FOR EACH ROW EXECUTE FUNCTION public.handle_timetable_change_notify();

-- Branch details changed.
CREATE OR REPLACE FUNCTION public.handle_branch_update_notify()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    k TEXT;
    v_changed BOOLEAN := FALSE;
BEGIN
    IF auth.uid() IS NULL THEN RETURN NEW; END IF;
    FOREACH k IN ARRAY ARRAY['name', 'display_name', 'description', 'address', 'contact_phone', 'contact_email',
                             'phone', 'email', 'logo_url', 'logo_position', 'logo_size', 'brand_primary',
                             'brand_secondary', 'timezone'] LOOP
        IF (to_jsonb(NEW) -> k) IS DISTINCT FROM (to_jsonb(OLD) -> k) THEN v_changed := TRUE; END IF;
    END LOOP;
    IF NOT v_changed THEN RETURN NEW; END IF;
    PERFORM public.notify_users(
        array_remove(public.branch_audience(NEW.id), auth.uid()), 'system', 'Branch information updated',
        COALESCE(NULLIF(NEW.display_name, ''), NEW.name) || ' has updated its branch details.',
        jsonb_build_object('branch_id', NEW.id, 'route', '/member/branch'),
        'branch:' || NEW.id::text);
    RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_branch_update_notify ON public.branches;
CREATE TRIGGER trg_branch_update_notify
    AFTER UPDATE ON public.branches
    FOR EACH ROW EXECUTE FUNCTION public.handle_branch_update_notify();

-- Routes for notifications created by earlier migrations.
CREATE OR REPLACE FUNCTION public.handle_notification_route()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
    IF NEW.data_payload ? 'route' THEN RETURN NEW; END IF;
    NEW.data_payload := COALESCE(NEW.data_payload, '{}'::jsonb) || jsonb_build_object('route',
        CASE NEW.category
            WHEN 'announcement' THEN '/member/announcements'
            WHEN 'chat' THEN '/chat'
            WHEN 'message' THEN CASE WHEN NEW.data_payload ? 'sender_id'
                                     THEN '/messages/' || (NEW.data_payload->>'sender_id') ELSE '/messages' END
            WHEN 'attendance' THEN '/member/attendance/history'
            WHEN 'request' THEN '/member/requests'
            ELSE '/member/notifications'
        END);
    RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_notification_route ON public.notifications;
CREATE TRIGGER trg_notification_route
    BEFORE INSERT ON public.notifications
    FOR EACH ROW EXECUTE FUNCTION public.handle_notification_route();

-- ---------------------------------------------------------------------------
-- 5. Scheduled verification sessions (built on schedule_sessions,
--    session_assignments and attendance_records)
-- ---------------------------------------------------------------------------
ALTER TABLE public.schedule_sessions
    ADD COLUMN IF NOT EXISTS session_kind TEXT NOT NULL DEFAULT 'class',
    ADD COLUMN IF NOT EXISTS notes TEXT,
    ADD COLUMN IF NOT EXISTS created_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS includes_all_members BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS cancel_reason TEXT,
    ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ;
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'schedule_sessions_kind') THEN
        ALTER TABLE public.schedule_sessions ADD CONSTRAINT schedule_sessions_kind
            CHECK (session_kind IN ('class', 'verification'));
    END IF;
END $$;
CREATE INDEX IF NOT EXISTS idx_sessions_verification
    ON public.schedule_sessions (branch_id, start_time) WHERE session_kind = 'verification';
CREATE INDEX IF NOT EXISTS idx_session_assignments_user ON public.session_assignments (user_id);

-- Now that the column exists, the schedule trigger can be attached.
DROP TRIGGER IF EXISTS trg_schedule_change_notify ON public.schedule_sessions;
CREATE TRIGGER trg_schedule_change_notify
    AFTER INSERT OR UPDATE OR DELETE ON public.schedule_sessions
    FOR EACH ROW EXECUTE FUNCTION public.handle_schedule_change_notify();

-- Create (p_session_id NULL) or edit a verification session. p_member_ids NULL
-- means every active member of the branch.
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
BEGIN
    IF v_uid IS NULL OR NOT public.has_branch_permission(p_branch_id, 'schedules.create_session') THEN
        RAISE EXCEPTION 'You do not have permission to schedule verifications.' USING ERRCODE = '42501';
    END IF;
    IF char_length(v_title) NOT BETWEEN 1 AND 120 THEN
        RAISE EXCEPTION 'Give the verification a title (up to 120 characters).' USING ERRCODE = '22023';
    END IF;
    IF p_starts_at IS NULL OR p_ends_at IS NULL OR p_ends_at <= p_starts_at THEN
        RAISE EXCEPTION 'The end time must be after the start time.' USING ERRCODE = '22023';
    END IF;
    IF p_ends_at - p_starts_at > INTERVAL '7 days' THEN
        RAISE EXCEPTION 'A verification can last at most 7 days.' USING ERRCODE = '22023';
    END IF;
    IF char_length(COALESCE(p_notes, '')) > 1000 THEN
        RAISE EXCEPTION 'Notes can be up to 1000 characters.' USING ERRCODE = '22023';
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
    END IF;
    IF cardinality(v_members) = 0 THEN
        RAISE EXCEPTION 'Choose at least one member.' USING ERRCODE = '22023';
    END IF;

    IF p_session_id IS NULL THEN
        IF p_starts_at < now() - INTERVAL '1 hour' THEN
            RAISE EXCEPTION 'The start time is in the past.' USING ERRCODE = '22023';
        END IF;
        INSERT INTO public.schedule_sessions (branch_id, title, start_time, end_time,
                                              check_in_window_minutes_before, check_in_window_minutes_after,
                                              status, session_kind, notes, created_by, includes_all_members)
        VALUES (p_branch_id, v_title, p_starts_at, p_ends_at, 15, 15, 'scheduled', 'verification',
                NULLIF(trim(COALESCE(p_notes, '')), ''), v_uid, p_member_ids IS NULL)
        RETURNING * INTO v_session;
    ELSE
        SELECT * INTO v_session FROM public.schedule_sessions
        WHERE id = p_session_id AND branch_id = p_branch_id AND session_kind = 'verification' FOR UPDATE;
        IF v_session.id IS NULL THEN
            RAISE EXCEPTION 'Verification session not found.' USING ERRCODE = 'P0002';
        END IF;
        IF v_session.status = 'cancelled' THEN
            RAISE EXCEPTION 'This verification was cancelled.' USING ERRCODE = '22023';
        END IF;
        v_changed := v_session.title <> v_title OR v_session.start_time <> p_starts_at OR v_session.end_time <> p_ends_at;
        SELECT COALESCE(array_agg(user_id), ARRAY[]::UUID[]) INTO v_old
        FROM public.session_assignments WHERE session_id = v_session.id;
        UPDATE public.schedule_sessions
        SET title = v_title, start_time = p_starts_at, end_time = p_ends_at,
            notes = NULLIF(trim(COALESCE(p_notes, '')), ''), includes_all_members = p_member_ids IS NULL,
            updated_at = now()
        WHERE id = v_session.id
        RETURNING * INTO v_session;
        DELETE FROM public.session_assignments
        WHERE session_id = v_session.id AND NOT (user_id = ANY (v_members));
    END IF;

    INSERT INTO public.session_assignments (session_id, user_id, assignment_type)
    SELECT v_session.id, m, 'verification' FROM unnest(v_members) m
    ON CONFLICT (session_id, user_id) DO NOTHING;

    v_when := public.branch_time_text(p_branch_id, p_starts_at);
    PERFORM public.notify_users(
        ARRAY(SELECT m FROM unnest(v_members) m WHERE NOT (m = ANY (v_old))), 'attendance', 'Verification scheduled',
        v_title || ' on ' || v_when || '. Open Kivora at that time to verify.',
        jsonb_build_object('branch_id', p_branch_id, 'session_id', v_session.id, 'route', '/member/verifications'));
    IF v_changed THEN
        PERFORM public.notify_users(
            ARRAY(SELECT m FROM unnest(v_members) m WHERE m = ANY (v_old)), 'attendance', 'Verification changed',
            v_title || ' is now on ' || v_when || '.',
            jsonb_build_object('branch_id', p_branch_id, 'session_id', v_session.id, 'route', '/member/verifications'));
    END IF;
    PERFORM public.notify_users(
        ARRAY(SELECT m FROM unnest(v_old) m WHERE NOT (m = ANY (v_members))), 'attendance', 'Verification cancelled',
        'You no longer need to attend "' || v_title || '".',
        jsonb_build_object('branch_id', p_branch_id, 'session_id', v_session.id, 'route', '/member/verifications'));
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
BEGIN
    SELECT * INTO v_session FROM public.schedule_sessions
    WHERE id = p_session_id AND session_kind = 'verification' FOR UPDATE;
    IF v_session.id IS NULL THEN
        RAISE EXCEPTION 'Verification session not found.' USING ERRCODE = 'P0002';
    END IF;
    IF NOT public.has_branch_permission(v_session.branch_id, 'schedules.create_session') THEN
        RAISE EXCEPTION 'You do not have permission to cancel verifications.' USING ERRCODE = '42501';
    END IF;
    IF v_session.status = 'cancelled' THEN RETURN; END IF;
    UPDATE public.schedule_sessions
    SET status = 'cancelled', cancel_reason = NULLIF(trim(COALESCE(p_reason, '')), ''), updated_at = now()
    WHERE id = p_session_id;
    SELECT COALESCE(array_agg(user_id), ARRAY[]::UUID[]) INTO v_users
    FROM public.session_assignments WHERE session_id = p_session_id;
    PERFORM public.notify_users(
        v_users, 'attendance', 'Verification cancelled',
        '"' || v_session.title || '" on ' || public.branch_time_text(v_session.branch_id, v_session.start_time)
            || ' was cancelled.' || COALESCE(' Reason: ' || NULLIF(trim(COALESCE(p_reason, '')), ''), ''),
        jsonb_build_object('branch_id', v_session.branch_id, 'session_id', p_session_id, 'route', '/member/verifications'));
END;
$$;

-- Sessions of a branch with counts (admins and people allowed to schedule).
CREATE OR REPLACE FUNCTION public.verification_sessions_overview(p_branch_id UUID)
RETURNS TABLE (session_id UUID, title TEXT, starts_at TIMESTAMPTZ, ends_at TIMESTAMPTZ, status TEXT,
               notes TEXT, includes_all_members BOOLEAN, participants INTEGER, verified INTEGER,
               needs_review INTEGER, cancel_reason TEXT)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
BEGIN
    IF NOT public.has_branch_permission(p_branch_id, 'schedules.create_session') THEN
        RAISE EXCEPTION 'You do not have permission to view verification sessions.' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    SELECT s.id, s.title, s.start_time, s.end_time,
           CASE WHEN s.status = 'cancelled' THEN 'cancelled'
                WHEN now() < s.start_time - make_interval(mins => s.check_in_window_minutes_before) THEN 'scheduled'
                WHEN now() <= s.end_time THEN 'open'
                ELSE 'closed' END,
           s.notes, s.includes_all_members,
           (SELECT count(*)::INT FROM public.session_assignments a WHERE a.session_id = s.id),
           (SELECT count(*)::INT FROM public.attendance_records r
             WHERE r.session_id = s.id AND r.overall_verification_status = 'passed'),
           (SELECT count(*)::INT FROM public.attendance_records r
             WHERE r.session_id = s.id AND r.overall_verification_status IN ('needs_review', 'failed')),
           s.cancel_reason
    FROM public.schedule_sessions s
    WHERE s.branch_id = p_branch_id AND s.session_kind = 'verification'
    ORDER BY s.start_time DESC
    LIMIT 200;
END;
$$;

-- Participants of one session with their result. Member IDs only for people
-- allowed to see them.
CREATE OR REPLACE FUNCTION public.verification_session_participants(p_session_id UUID)
RETURNS TABLE (user_id UUID, full_name TEXT, avatar_url TEXT, class_name TEXT, member_id TEXT,
               attendance_status TEXT, verification_status TEXT, checked_in_at TIMESTAMPTZ)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_branch UUID;
    v_ids BOOLEAN;
BEGIN
    SELECT branch_id INTO v_branch FROM public.schedule_sessions
    WHERE id = p_session_id AND session_kind = 'verification';
    IF v_branch IS NULL THEN
        RAISE EXCEPTION 'Verification session not found.' USING ERRCODE = 'P0002';
    END IF;
    IF NOT public.has_branch_permission(v_branch, 'schedules.create_session') THEN
        RAISE EXCEPTION 'You do not have permission to view this verification.' USING ERRCODE = '42501';
    END IF;
    v_ids := public.has_branch_permission(v_branch, 'members.view_ids');
    RETURN QUERY
    SELECT a.user_id, p.full_name, p.avatar_url, p.class_name,
           CASE WHEN v_ids THEN mi.member_id END,
           r.status, r.overall_verification_status, r.check_in_time
    FROM public.session_assignments a
    JOIN public.profiles p ON p.id = a.user_id
    LEFT JOIN public.member_ids mi ON mi.user_id = a.user_id
    LEFT JOIN public.attendance_records r ON r.session_id = a.session_id AND r.user_id = a.user_id
    WHERE a.session_id = p_session_id
    ORDER BY p.full_name;
END;
$$;

-- The signed-in member's verification sessions (upcoming and the last 14 days).
CREATE OR REPLACE FUNCTION public.my_verification_sessions()
RETURNS TABLE (session_id UUID, branch_id UUID, title TEXT, starts_at TIMESTAMPTZ, ends_at TIMESTAMPTZ,
               status TEXT, notes TEXT, attendance_status TEXT, verification_status TEXT, checked_in_at TIMESTAMPTZ)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
    SELECT s.id, s.branch_id, s.title, s.start_time, s.end_time,
           CASE WHEN s.status = 'cancelled' THEN 'cancelled'
                WHEN now() < s.start_time - make_interval(mins => s.check_in_window_minutes_before) THEN 'scheduled'
                WHEN now() <= s.end_time THEN 'open'
                ELSE 'closed' END,
           s.notes, r.status, r.overall_verification_status, r.check_in_time
    FROM public.session_assignments a
    JOIN public.schedule_sessions s ON s.id = a.session_id AND s.session_kind = 'verification'
    LEFT JOIN public.attendance_records r ON r.session_id = s.id AND r.user_id = a.user_id
    WHERE a.user_id = auth.uid() AND s.end_time > now() - INTERVAL '14 days'
      AND public.user_in_branch(auth.uid(), s.branch_id)
    ORDER BY s.start_time;
$$;

REVOKE ALL ON FUNCTION public.save_verification_session(UUID, TEXT, TIMESTAMPTZ, TIMESTAMPTZ, UUID[], TEXT, UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.cancel_verification_session(UUID, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.verification_sessions_overview(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.verification_session_participants(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.my_verification_sessions() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.save_verification_session(UUID, TEXT, TIMESTAMPTZ, TIMESTAMPTZ, UUID[], TEXT, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.cancel_verification_session(UUID, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.verification_sessions_overview(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.verification_session_participants(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.my_verification_sessions() TO authenticated;

-- Check-in: a verification session only counts for the members chosen for it.
CREATE OR REPLACE FUNCTION public.record_attendance(
    p_action TEXT,
    p_branch_id UUID DEFAULT NULL,
    p_latitude DOUBLE PRECISION DEFAULT NULL,
    p_longitude DOUBLE PRECISION DEFAULT NULL,
    p_accuracy_meters DOUBLE PRECISION DEFAULT NULL,
    p_biometric_verified BOOLEAN DEFAULT NULL,
    p_client_metadata JSONB DEFAULT '{}'::jsonb,
    p_wifi_ssid TEXT DEFAULT NULL,
    p_wifi_bssid TEXT DEFAULT NULL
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
    v_net TEXT := 'unavailable';
    v_overall TEXT;
    v_status TEXT;
    v_message TEXT;
    v_meta JSONB := COALESCE(p_client_metadata, '{}'::jsonb);
    v_ssid TEXT := NULLIF(trim(COALESCE(p_wifi_ssid, '')), '');
    v_bssid TEXT := lower(NULLIF(trim(COALESCE(p_wifi_bssid, '')), ''));
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'You must be signed in to record attendance.' USING ERRCODE = '42501';
    END IF;
    IF p_action NOT IN ('check_in', 'check_out') THEN
        RAISE EXCEPTION 'Action must be check_in or check_out.' USING ERRCODE = '22023';
    END IF;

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
             jsonb_build_object('branch_id', v_branch.id, 'action', p_action, 'distance_m', round(v_distance::NUMERIC, 1),
                                'accuracy_m', p_accuracy_meters, 'radius_m', v_branch.geofence_radius_meters),
             CASE WHEN v_gps = 'failed' THEN 'Outside branch geofence or location unavailable' END),
            ('biometric', v_bio, v_branch.verify_fingerprint,
             jsonb_build_object('branch_id', v_branch.id, 'action', p_action),
             CASE WHEN v_bio = 'failed' THEN 'Fingerprint not verified on device' END),
            ('network', v_net, v_branch.verify_wifi,
             jsonb_build_object('branch_id', v_branch.id, 'action', p_action, 'ssid', v_ssid),
             CASE WHEN v_net = 'failed' THEN 'Not on an approved Wi-Fi network' END)
        ) AS f(factor, result, enabled, evidence, reason)
        WHERE f.enabled;
        RETURN jsonb_build_object(
            'success', FALSE, 'action', p_action, 'overall', v_overall,
            'gps', v_gps, 'biometric', v_bio, 'wifi', v_net, 'distance_m', round(v_distance::NUMERIC, 1),
            'radius_m', v_branch.geofence_radius_meters, 'branch_name', v_branch.name,
            'message', COALESCE(v_message, 'Verification failed.')
        );
    END IF;

    IF p_action = 'check_in' THEN
        SELECT * INTO v_session FROM public.schedule_sessions s
        WHERE s.branch_id = v_branch.id AND NOT s.is_auto_daily AND s.status <> 'cancelled'
          AND (s.session_kind <> 'verification'
               OR EXISTS (SELECT 1 FROM public.session_assignments sa WHERE sa.session_id = s.id AND sa.user_id = v_uid))
          AND v_now BETWEEN s.start_time - make_interval(mins => s.check_in_window_minutes_before) AND s.end_time
        -- The member's own verification session comes first.
        ORDER BY (s.session_kind = 'verification') DESC, s.start_time LIMIT 1;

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
        'record_id', v_record.id, 'status', v_record.status, 'overall', v_overall,
        'gps', v_gps, 'biometric', v_bio, 'wifi', v_net, 'distance_m', round(v_distance::NUMERIC, 1),
        'radius_m', v_branch.geofence_radius_meters,
        'check_in_time', v_record.check_in_time, 'check_out_time', v_record.check_out_time,
        'duration_seconds', v_record.duration_seconds,
        'session_title', v_session.title, 'branch_name', v_branch.name
    );
END;
$$;


-- ---------------------------------------------------------------------------
-- 6. Digital ID lookup in one query
-- ---------------------------------------------------------------------------
-- p_user_id comes from a scanned (server-checked) QR code; p_member_id is typed
-- by a verifier and needs permission to view member IDs.
CREATE OR REPLACE FUNCTION public.verify_branch_member(
    p_branch_id UUID,
    p_user_id UUID DEFAULT NULL,
    p_member_id TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_target UUID := p_user_id;
    v_can_ids BOOLEAN;
    v_row RECORD;
BEGIN
    IF v_uid IS NULL OR NOT public.user_in_branch(v_uid, p_branch_id) THEN
        RAISE EXCEPTION 'You can only check IDs from your own branch.' USING ERRCODE = '42501';
    END IF;
    v_can_ids := public.has_branch_permission(p_branch_id, 'members.view_ids');
    IF p_member_id IS NOT NULL THEN
        IF NOT v_can_ids THEN
            RAISE EXCEPTION 'You are not allowed to look people up by member ID.' USING ERRCODE = '42501';
        END IF;
        IF trim(p_member_id) !~ '^[0-9]{6}$' THEN
            RETURN jsonb_build_object('valid', FALSE, 'reason', 'invalid', 'message', 'A member ID has 6 digits.');
        END IF;
        SELECT user_id INTO v_target FROM public.member_ids WHERE member_id = trim(p_member_id);
    END IF;
    IF v_target IS NULL THEN
        RETURN jsonb_build_object('valid', FALSE, 'reason', 'unknown', 'message', 'No member has this ID.');
    END IF;

    SELECT p.id, p.full_name, p.avatar_url, p.class_name, p.account_status, mi.member_id,
           COALESCE(NULLIF(b.display_name, ''), b.name) AS branch_name,
           EXISTS (SELECT 1 FROM public.user_branch_assignments u
                   WHERE u.user_id = p.id AND u.branch_id = p_branch_id AND u.is_active) AS active,
           EXISTS (SELECT 1 FROM public.user_branch_assignments u
                   WHERE u.user_id = p.id AND u.branch_id = p_branch_id) AS was_member,
           (b.created_by = p.id) AS is_owner
    INTO v_row
    FROM public.profiles p
    JOIN public.branches b ON b.id = p_branch_id
    LEFT JOIN public.member_ids mi ON mi.user_id = p.id
    WHERE p.id = v_target;

    -- People who never belonged to this branch are not described at all.
    IF v_row.id IS NULL OR NOT (v_row.was_member OR v_row.is_owner) THEN
        RETURN jsonb_build_object('valid', FALSE, 'reason', 'not_member',
                                  'message', 'This person is not a member of your branch.');
    END IF;
    RETURN jsonb_build_object(
        'valid', (v_row.active OR v_row.is_owner) AND v_row.account_status <> 'suspended',
        'reason', CASE WHEN NOT (v_row.active OR v_row.is_owner) THEN 'removed'
                       WHEN v_row.account_status = 'suspended' THEN 'suspended' END,
        'message', CASE WHEN NOT (v_row.active OR v_row.is_owner) THEN 'This person is no longer a member of the branch.'
                        WHEN v_row.account_status = 'suspended' THEN 'This account is suspended.'
                        ELSE 'Verified member.' END,
        'member', jsonb_build_object(
            'user_id', v_row.id, 'full_name', v_row.full_name, 'avatar_url', v_row.avatar_url,
            'class_name', v_row.class_name, 'branch_name', v_row.branch_name,
            'member_id', CASE WHEN v_can_ids OR v_row.id = v_uid THEN v_row.member_id END));
END;
$$;
REVOKE ALL ON FUNCTION public.verify_branch_member(UUID, UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.verify_branch_member(UUID, UUID, TEXT) TO authenticated;

-- ---------------------------------------------------------------------------
-- 7. Profile privacy: phone number and identifier only for the person and the
--    people allowed to see member details.
-- ---------------------------------------------------------------------------
REVOKE SELECT ON public.profiles FROM anon, authenticated;
GRANT SELECT (id, full_name, email, avatar_url, class_name, account_status, created_at, updated_at)
    ON public.profiles TO authenticated;

CREATE OR REPLACE FUNCTION public.my_private_profile()
RETURNS TABLE (phone_number TEXT, identifier_code TEXT)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
    SELECT p.phone_number, p.identifier_code FROM public.profiles p WHERE p.id = auth.uid();
$$;

CREATE OR REPLACE FUNCTION public.branch_members_private(p_branch_id UUID)
RETURNS TABLE (user_id UUID, phone_number TEXT, identifier_code TEXT)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
BEGIN
    IF NOT (public.is_branch_manager(p_branch_id) OR public.has_branch_permission(p_branch_id, 'members.view_ids')) THEN
        RETURN;
    END IF;
    RETURN QUERY
    SELECT p.id, p.phone_number, p.identifier_code
    FROM public.profiles p
    WHERE p.id IN (SELECT uba.user_id FROM public.user_branch_assignments uba WHERE uba.branch_id = p_branch_id);
END;
$$;
REVOKE ALL ON FUNCTION public.my_private_profile() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.branch_members_private(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_private_profile() TO authenticated;
GRANT EXECUTE ON FUNCTION public.branch_members_private(UUID) TO authenticated;

-- The member directory: other members only get each person's name, photo and
-- whether they are an admin. Email, class and member ID are only returned to
-- the person themself, branch admins and roles allowed to see member details.
CREATE OR REPLACE FUNCTION public.branch_member_directory(p_branch_id UUID, p_query TEXT DEFAULT NULL)
RETURNS TABLE (user_id UUID, full_name TEXT, email TEXT, avatar_url TEXT, class_name TEXT,
               role TEXT, is_admin BOOLEAN, member_id TEXT, joined_at TIMESTAMPTZ)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_ids BOOLEAN;
    v_details BOOLEAN;
    v_q TEXT := NULLIF(trim(COALESCE(p_query, '')), '');
BEGIN
    IF NOT (public.is_branch_member(p_branch_id) OR public.is_branch_manager(p_branch_id)) THEN
        RAISE EXCEPTION 'You are not a member of this branch.' USING ERRCODE = '42501';
    END IF;
    v_ids := public.has_branch_permission(p_branch_id, 'members.view_ids');
    v_details := v_ids OR public.is_branch_manager(p_branch_id);
    RETURN QUERY
    SELECT p.id, p.full_name,
           CASE WHEN v_details OR p.id = auth.uid() THEN p.email END,
           p.avatar_url,
           CASE WHEN v_details OR p.id = auth.uid() THEN p.class_name END,
           uba.role,
           uba.role IN ('branch_manager', 'branch_admin', 'web_admin'),
           CASE WHEN v_ids OR p.id = auth.uid() THEN mi.member_id END,
           uba.effective_from
    FROM public.user_branch_assignments uba
    JOIN public.profiles p ON p.id = uba.user_id
    LEFT JOIN public.member_ids mi ON mi.user_id = p.id
    WHERE uba.branch_id = p_branch_id AND uba.is_active
      AND (v_q IS NULL
           OR p.full_name ILIKE '%' || v_q || '%'
           OR (v_details AND p.email ILIKE '%' || v_q || '%')
           OR (v_ids AND mi.member_id = v_q))
    ORDER BY (uba.role = 'member'), p.full_name;
END;
$$;
REVOKE ALL ON FUNCTION public.branch_member_directory(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.branch_member_directory(UUID, TEXT) TO authenticated;

-- ---------------------------------------------------------------------------
-- 8. Logo size
-- ---------------------------------------------------------------------------
ALTER TABLE public.branches ADD COLUMN IF NOT EXISTS logo_size INTEGER NOT NULL DEFAULT 40;
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'branches_logo_size') THEN
        ALTER TABLE public.branches ADD CONSTRAINT branches_logo_size CHECK (logo_size BETWEEN 24 AND 96);
    END IF;
END $$;

-- ---------------------------------------------------------------------------
-- 9. Branch change feed: one small row per change, so every open app can
--    refresh exactly what changed. Readable only inside the branch.
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.branch_change_feed (
    id BIGSERIAL PRIMARY KEY,
    branch_id UUID NOT NULL REFERENCES public.branches(id) ON DELETE CASCADE,
    topic TEXT NOT NULL,
    user_id UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_branch_change_feed ON public.branch_change_feed (branch_id, id);
CREATE INDEX IF NOT EXISTS idx_branch_change_feed_age ON public.branch_change_feed (created_at);
ALTER TABLE public.branch_change_feed ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS branch_change_feed_select ON public.branch_change_feed;
-- A removed member still sees the row about their own removal.
CREATE POLICY branch_change_feed_select ON public.branch_change_feed FOR SELECT TO authenticated
    USING (public.is_branch_member(branch_id) OR public.is_branch_manager(branch_id) OR user_id = auth.uid());
REVOKE ALL ON public.branch_change_feed FROM anon, authenticated;
GRANT SELECT ON public.branch_change_feed TO authenticated;

CREATE OR REPLACE FUNCTION public.feed_branch_change(p_branch_id UUID, p_topic TEXT, p_user_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    IF p_branch_id IS NULL THEN RETURN; END IF;
    -- One row per branch, topic and person per transaction.
    INSERT INTO public.branch_change_feed (branch_id, topic, user_id)
    SELECT p_branch_id, p_topic, p_user_id
    WHERE NOT EXISTS (SELECT 1 FROM public.branch_change_feed f
                      WHERE f.branch_id = p_branch_id AND f.topic = p_topic
                        AND f.user_id IS NOT DISTINCT FROM p_user_id AND f.created_at = now());
    IF random() < 0.02 THEN
        DELETE FROM public.branch_change_feed WHERE created_at < now() - INTERVAL '2 days';
    END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.feed_branch_change(UUID, TEXT, UUID) FROM PUBLIC, anon, authenticated;

-- Generic trigger: TG_ARGV[0] = topic. Branch and person come from the row.
CREATE OR REPLACE FUNCTION public.handle_branch_feed()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v JSONB := to_jsonb(CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END);
    v_topic TEXT := TG_ARGV[0];
    v_branch UUID;
    v_user UUID := public.try_uuid(v->>'user_id');
BEGIN
    v_branch := CASE
        WHEN TG_TABLE_NAME = 'branches' THEN public.try_uuid(v->>'id')
        WHEN TG_TABLE_NAME = 'session_assignments' THEN
            (SELECT s.branch_id FROM public.schedule_sessions s WHERE s.id = public.try_uuid(v->>'session_id'))
        WHEN TG_TABLE_NAME = 'role_permissions' THEN
            (SELECT r.branch_id FROM public.role_definitions r WHERE r.id = public.try_uuid(v->>'role_id'))
        ELSE public.try_uuid(v->>'branch_id') END;
    PERFORM public.feed_branch_change(v_branch, v_topic, v_user);
    RETURN NULL;
END;
$$;

-- Profile changes go to every branch the person belongs to.
CREATE OR REPLACE FUNCTION public.handle_profile_feed()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE b UUID;
BEGIN
    IF NEW.full_name IS NOT DISTINCT FROM OLD.full_name AND NEW.avatar_url IS NOT DISTINCT FROM OLD.avatar_url
       AND NEW.class_name IS NOT DISTINCT FROM OLD.class_name AND NEW.email IS NOT DISTINCT FROM OLD.email THEN
        RETURN NULL;
    END IF;
    FOR b IN SELECT DISTINCT uba.branch_id FROM public.user_branch_assignments uba WHERE uba.user_id = NEW.id AND uba.is_active
             UNION SELECT br.id FROM public.branches br WHERE br.created_by = NEW.id LOOP
        PERFORM public.feed_branch_change(b, 'profiles', NEW.id);
    END LOOP;
    RETURN NULL;
END;
$$;

DO $$
DECLARE
    t RECORD;
BEGIN
    FOR t IN SELECT * FROM (VALUES
        ('announcements', 'announcements'),
        ('schedule_sessions', 'schedule'),
        ('session_assignments', 'schedule'),
        ('timetable_entries', 'timetable'),
        ('user_branch_assignments', 'members'),
        ('branch_role_members', 'roles'),
        ('role_permissions', 'roles'),
        ('role_definitions', 'roles'),
        ('branches', 'branch'),
        ('attendance_records', 'attendance'),
        ('branch_membership_requests', 'requests'),
        ('correction_requests', 'requests')
    ) AS x(tbl, topic) LOOP
        IF to_regclass('public.' || t.tbl) IS NOT NULL THEN
            EXECUTE format('DROP TRIGGER IF EXISTS trg_feed_%s ON public.%I', t.tbl, t.tbl);
            EXECUTE format('CREATE TRIGGER trg_feed_%s AFTER INSERT OR UPDATE OR DELETE ON public.%I '
                           'FOR EACH ROW EXECUTE FUNCTION public.handle_branch_feed(%L)', t.tbl, t.tbl, t.topic);
        END IF;
    END LOOP;
END $$;
DROP TRIGGER IF EXISTS trg_feed_profiles ON public.profiles;
CREATE TRIGGER trg_feed_profiles AFTER UPDATE ON public.profiles
    FOR EACH ROW EXECUTE FUNCTION public.handle_profile_feed();

-- Realtime delivery for the feed (and notification settings stay server-side).
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime')
       AND NOT EXISTS (SELECT 1 FROM pg_publication_tables
                       WHERE pubname = 'supabase_realtime' AND schemaname = 'public'
                         AND tablename = 'branch_change_feed') THEN
        ALTER PUBLICATION supabase_realtime ADD TABLE public.branch_change_feed;
    END IF;
END $$;

COMMIT;
NOTIFY pgrst, 'reload schema';
