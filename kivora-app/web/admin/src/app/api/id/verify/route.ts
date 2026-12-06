import { z } from 'zod';
import { parseBody } from '@/lib/server/email-verification';
import { ApiError, handleError, json, preflight, readJson } from '@/lib/server/http';
import { verifyIdToken } from '@/lib/server/id-card';
import { requireUser, rpcError } from '@/lib/server/supabase';

export const runtime = 'nodejs';
export const OPTIONS = preflight;

const schema = z.object({ token: z.string().trim().min(10).max(2000) });

/**
 * Checks a scanned digital ID. Only people in the same branch get an answer;
 * the member ID is included only for scanners allowed to see member IDs.
 * Details are read live, so a changed name or photo shows immediately.
 * Removed and suspended members are reported as such; people who never
 * belonged to the branch are not described.
 */
export async function POST(request: Request) {
  try {
    const { user, client } = await requireUser(request);
    const { token } = parseBody(schema, await readJson(request));
    const check = verifyIdToken(token);
    if (!check.ok) {
      const message = check.reason === 'expired' ? 'This ID code has expired. Ask the member to reopen their digital ID.' : 'This is not a valid Kivora ID code.';
      return json(request, { valid: false, reason: check.reason, message });
    }
    const { sub, bid } = check.payload;

    // One database call (migration 00019): checks the scanner's branch, the
    // member's status and whether member IDs may be shown.
    const { data, error } = await client.rpc('verify_branch_member', { p_branch_id: bid, p_user_id: sub });
    if (error) throw rpcError(error);
    return json(request, { ...(data as Record<string, unknown>), issued_at: new Date(check.payload.iat * 1000).toISOString() });
  } catch (error) {
    return handleError(request, error);
  }
}
