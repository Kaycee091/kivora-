import { createClient } from '@supabase/supabase-js';
import { z } from 'zod';
import { parseBody } from '@/lib/server/email-verification';
import { getSupabasePublicConfig } from '@/lib/server/env';
import { ApiError, handleError, json, preflight, readJson } from '@/lib/server/http';
import { getAdmin, requireUser, rpcError } from '@/lib/server/supabase';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';
export const OPTIONS = preflight;

const schema = z.object({
  password: z.string().min(1, 'Enter your password to confirm.').max(200),
});

/** About 100 years: Supabase has no "forever"; the account stays blocked. */
const BLOCKED_FOR = '876000h';

/**
 * Deactivates the signed-in person's own account. The account is taken from
 * the verified session token, never from the request body, so nobody can
 * deactivate someone else. Steps:
 *   1. confirm the password,
 *   2. end memberships, roles, open requests and push devices (database,
 *      deactivate_my_account() in migration 00020; history is kept),
 *   3. block sign-in and end every session on every device.
 * Nothing is deleted.
 */
export async function POST(request: Request) {
  try {
    const { user, client } = await requireUser(request);
    const input = parseBody(schema, await readJson(request));
    if (!user.email) throw new ApiError(400, 'This account has no email address to confirm with.');

    const { url, anonKey } = getSupabasePublicConfig();
    const check = createClient(url, anonKey, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data: signIn, error: signInError } = await check.auth.signInWithPassword({
      email: user.email,
      password: input.password,
    });
    if (signInError || signIn.user?.id !== user.id) {
      throw new ApiError(403, 'That password is not correct.');
    }

    const { error } = await client.rpc('deactivate_my_account');
    if (error) {
      if (error.code === 'PGRST202' || error.code === '42883') {
        throw new ApiError(503, 'Account deactivation needs the latest database update (migration 00020).');
      }
      throw rpcError(error);
    }

    const admin = getAdmin();
    const { error: banError } = await admin.auth.admin.updateUserById(user.id, { ban_duration: BLOCKED_FOR });
    if (banError) {
      console.error('[account] could not block sign-in', banError.message);
      throw new ApiError(500, 'Your account was deactivated, but sign-in could not be blocked. Please contact support.');
    }
    // End every session (all devices). Bans also stop token refresh, so this is a belt-and-braces step.
    const token = /^Bearer\s+(.+)$/i.exec(request.headers.get('authorization') ?? '')?.[1]?.trim();
    if (token) await admin.auth.admin.signOut(token, 'global').catch(() => undefined);
    if (signIn.session?.access_token) {
      await admin.auth.admin.signOut(signIn.session.access_token, 'global').catch(() => undefined);
    }

    return json(request, { message: 'Your account has been deactivated.' });
  } catch (error) {
    return handleError(request, error);
  }
}
