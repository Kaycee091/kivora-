import { z } from 'zod';
import { parseBody } from '@/lib/server/email-verification';
import { ApiError, handleError, json, preflight, readJson } from '@/lib/server/http';
import { verifyIdToken } from '@/lib/server/id-card';
import { getAdmin, requireUser, rpcError } from '@/lib/server/supabase';

export const runtime = 'nodejs';
export const OPTIONS = preflight;

const schema = z.object({ token: z.string().trim().min(10).max(2000) });

/**
 * Checks a scanned digital ID. Only people in the same branch get an answer;
 * the member ID is included only for scanners allowed to see member IDs.
 * Details are read live, so a changed name or photo shows immediately.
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

    const { data: scannerInBranch, error: e1 } = await client.rpc('user_in_branch', { target_user_id: user.id, lookup_branch_id: bid });
    if (e1) throw rpcError(e1);
    if (!scannerInBranch) throw new ApiError(403, 'You can only check IDs from your own branch.');

    const admin = getAdmin();
    const { data: active, error: e2 } = await admin.rpc('user_in_branch', { target_user_id: sub, lookup_branch_id: bid });
    if (e2) throw rpcError(e2);
    const { data: profile } = await admin.from('profiles').select('full_name, avatar_url, class_name, account_status').eq('id', sub).maybeSingle();
    const { data: branch } = await admin.from('branches').select('name, display_name').eq('id', bid).maybeSingle();
    const { data: canSeeIds } = await client.rpc('has_branch_permission', { lookup_branch_id: bid, permission: 'members.view_ids' });
    let memberId: string | null = null;
    if (canSeeIds === true || sub === user.id) {
      const { data: mid } = await admin.from('member_ids').select('member_id').eq('user_id', sub).maybeSingle();
      memberId = (mid?.member_id as string | undefined) ?? null;
    }

    return json(request, {
      valid: Boolean(active) && profile?.account_status !== 'suspended',
      reason: !active ? 'not_member' : profile?.account_status === 'suspended' ? 'suspended' : null,
      message: !active ? 'This person is no longer a member of the branch.' : profile?.account_status === 'suspended' ? 'This account is suspended.' : 'Verified member.',
      member: {
        full_name: profile?.full_name ?? null,
        avatar_url: profile?.avatar_url ?? null,
        class_name: profile?.class_name ?? null,
        member_id: memberId,
        branch_name: branch?.display_name || branch?.name || null,
      },
      issued_at: new Date(check.payload.iat * 1000).toISOString(),
    });
  } catch (error) {
    return handleError(request, error);
  }
}
