-- =============================================================================
-- 00018  Push notifications (Firebase Cloud Messaging)
-- -----------------------------------------------------------------------------
-- Requires 00017. Safe to run more than once.
-- Additive only: one new table, one new nullable column, three functions.
-- No existing row is changed or deleted.
--
-- How it works
--   * The app registers its FCM token after sign-in (register_push_token) and
--     removes it on sign-out (unregister_push_token).
--   * Every row in public.notifications is a candidate for a push. The Kivora
--     API server calls claim_push_notifications() (service role only), which
--     marks recent unsent rows as sent and returns them with the recipient's
--     tokens, so each notification is pushed at most once even when several
--     servers poll at the same time.
--   * Notifications older than the claim window (15 minutes by default) are
--     never pushed, so old history is not sent when this is first deployed.
-- =============================================================================

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Device tokens
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.push_tokens (
    token TEXT PRIMARY KEY CHECK (char_length(token) BETWEEN 20 AND 4096),
    user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    platform TEXT NOT NULL CHECK (platform IN ('android', 'ios', 'web')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_push_tokens_user ON public.push_tokens(user_id);

ALTER TABLE public.push_tokens ENABLE ROW LEVEL SECURITY;

-- People can see their own devices; all writes go through the functions below.
DROP POLICY IF EXISTS push_tokens_select_own ON public.push_tokens;
CREATE POLICY push_tokens_select_own ON public.push_tokens
    FOR SELECT TO authenticated USING (user_id = auth.uid());

REVOKE ALL ON public.push_tokens FROM anon, authenticated;
GRANT SELECT ON public.push_tokens TO authenticated;
GRANT ALL ON public.push_tokens TO service_role;

-- Registers this device for the signed-in user. A token belongs to one device,
-- so when another account signs in on the same phone the token moves to it.
CREATE OR REPLACE FUNCTION public.register_push_token(p_token TEXT, p_platform TEXT)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Sign in to register for notifications.' USING ERRCODE = '42501';
    END IF;
    IF p_token IS NULL OR char_length(p_token) NOT BETWEEN 20 AND 4096 THEN
        RAISE EXCEPTION 'Invalid push token.' USING ERRCODE = '22023';
    END IF;
    IF p_platform NOT IN ('android', 'ios', 'web') THEN
        RAISE EXCEPTION 'Invalid platform.' USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.push_tokens (token, user_id, platform)
    VALUES (p_token, v_uid, p_platform)
    ON CONFLICT (token) DO UPDATE
        SET user_id = EXCLUDED.user_id, platform = EXCLUDED.platform, updated_at = now();

    -- Keep at most 10 devices per person (the most recently used ones).
    DELETE FROM public.push_tokens t
    WHERE t.user_id = v_uid
      AND t.token IN (SELECT token FROM public.push_tokens WHERE user_id = v_uid
                      ORDER BY updated_at DESC OFFSET 10);
END;
$$;

-- Removes this device from the signed-in user (called on sign-out).
CREATE OR REPLACE FUNCTION public.unregister_push_token(p_token TEXT)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
    DELETE FROM public.push_tokens WHERE token = p_token AND user_id = auth.uid();
$$;

REVOKE ALL ON FUNCTION public.register_push_token(TEXT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.unregister_push_token(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.register_push_token(TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.unregister_push_token(TEXT) TO authenticated;

-- ---------------------------------------------------------------------------
-- 2. Delivery marker on notifications
-- ---------------------------------------------------------------------------
ALTER TABLE public.notifications ADD COLUMN IF NOT EXISTS push_sent_at TIMESTAMPTZ;
CREATE INDEX IF NOT EXISTS idx_notifications_push_pending
    ON public.notifications(created_at) WHERE push_sent_at IS NULL;

-- Server only: marks up to p_limit recent unsent notifications as sent and
-- returns them with the recipient's device tokens.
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
           coalesce((SELECT array_agg(t.token ORDER BY t.updated_at DESC)
                     FROM public.push_tokens t WHERE t.user_id = m.user_id), ARRAY[]::TEXT[])
    FROM marked m;
END;
$$;

REVOKE ALL ON FUNCTION public.claim_push_notifications(INTEGER, INTERVAL) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_push_notifications(INTEGER, INTERVAL) TO service_role;

COMMIT;
