import { z } from 'zod';
import { parseBody } from '@/lib/server/email-verification';
import { handleError, json, preflight, readJson } from '@/lib/server/http';
import { requireUser, rpcError } from '@/lib/server/supabase';

export const runtime = 'nodejs';
export const OPTIONS = preflight;

const schema = z.object({
  inviteCode: z.string().trim().min(4, 'Invitation code is required.').max(64),
  photoPath: z.string().trim().max(300).optional(),
  submittedData: z.record(z.unknown()).optional(),
});

export async function POST(request: Request) {
  try {
    const { client } = await requireUser(request);
    const input = parseBody(schema, await readJson(request));
    const { data, error } = await client.rpc('submit_membership_request', {
      p_invite_code: input.inviteCode,
      p_submitted_data: input.submittedData ?? {},
      p_photo_path: input.photoPath ?? null,
    });
    if (error) throw rpcError(error);
    return json(request, { message: 'Membership request submitted.', request: data });
  } catch (error) {
    return handleError(request, error);
  }
}
