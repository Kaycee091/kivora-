import { createClient } from '@supabase/supabase-js';
import { z } from 'zod';
import { parseBody } from '@/lib/server/email-verification';
import { getSupabasePublicConfig } from '@/lib/server/env';
import { ApiError, handleError, json, preflight, readJson } from '@/lib/server/http';
import { getAdmin } from '@/lib/server/supabase';

export const runtime = 'nodejs';
export const OPTIONS = preflight;

const schema = z.object({
  memberId: z.string().trim().regex(/^\d{6}$/, 'Member ID must be 6 digits.'),
  password: z.string().min(1, 'Enter your password.').max(72),
});

// One answer for an unknown ID and a wrong password, so IDs can't be probed.
const INVALID = 'Incorrect member ID or password.';

/**
 * Signs in with a member ID instead of an email. The server maps the ID to the
 * account's email (the client never learns it) and signs in through Supabase
 * Auth with the user's own password, so the usual password checks, rate limits
 * and unverified-email rules all still apply.
 */
export async function POST(request: Request) {
  try {
    const { memberId, password } = parseBody(schema, await readJson(request));
    const admin = getAdmin();
    const { data: row, error } = await admin.from('member_ids').select('user_id').eq('member_id', memberId).maybeSingle();
    if (error) throw new Error(`member_ids lookup failed: ${error.message}`);
    if (!row) throw new ApiError(401, INVALID);

    const { data: userData, error: userError } = await admin.auth.admin.getUserById(row.user_id as string);
    const email = userData?.user?.email;
    if (userError || !email) throw new ApiError(401, INVALID);

    const { url, anonKey } = getSupabasePublicConfig();
    const anon = createClient(url, anonKey, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data: session, error: signInError } = await anon.auth.signInWithPassword({ email, password });
    if (signInError || !session.session) {
      if (signInError?.message?.toLowerCase().includes('not confirmed')) {
        throw new ApiError(403, 'Please verify your email address before signing in.');
      }
      if (signInError?.status === 429) throw new ApiError(429, 'Too many attempts. Please wait a moment and try again.');
      throw new ApiError(401, INVALID);
    }
    return json(request, {
      access_token: session.session.access_token,
      refresh_token: session.session.refresh_token,
      expires_in: session.session.expires_in,
    });
  } catch (error) {
    return handleError(request, error);
  }
}
