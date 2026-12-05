import { z } from 'zod';
import { parseBody } from '@/lib/server/email-verification';
import { ApiError, handleError, json, preflight, readJson } from '@/lib/server/http';
import { ID_TOKEN_TTL_SECONDS, signIdToken } from '@/lib/server/id-card';
import { requireUser, rpcError } from '@/lib/server/supabase';

export const runtime = 'nodejs';
export const OPTIONS = preflight;

const schema = z.object({ branchId: z.string().uuid('Choose a branch.') });

/** Issues a signed QR token for the caller's own digital ID in one of their branches. */
export async function POST(request: Request) {
  try {
    const { user, client } = await requireUser(request);
    const { branchId } = parseBody(schema, await readJson(request));
    const { data: inBranch, error } = await client.rpc('user_in_branch', { target_user_id: user.id, lookup_branch_id: branchId });
    if (error) throw rpcError(error);
    if (!inBranch) throw new ApiError(403, 'You are not a member of this branch.');
    return json(request, { token: signIdToken(user.id, branchId), expires_in: ID_TOKEN_TTL_SECONDS });
  } catch (error) {
    return handleError(request, error);
  }
}
