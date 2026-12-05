import { z } from 'zod';
import { parseBody } from '@/lib/server/email-verification';
import { handleError, json, preflight, readJson } from '@/lib/server/http';
import { requireUser, rpcError } from '@/lib/server/supabase';

export const runtime = 'nodejs';
export const OPTIONS = preflight;

const schema = z.object({
  name: z.string().trim().min(2, 'Branch name must be at least 2 characters.').max(120),
  organizationType: z.string().trim().max(60).optional(),
  address: z.string().trim().max(300).optional(),
  contactPhone: z.string().trim().max(40).optional(),
  contactEmail: z.string().trim().max(254).optional(),
  description: z.string().trim().max(1000).optional(),
});

// Creates a branch with the signed-in caller as its manager. The caller is
// taken from the access token; a user id in the body is ignored.
export async function POST(request: Request) {
  try {
    const { client } = await requireUser(request);
    const input = parseBody(schema, await readJson(request));
    const { data, error } = await client.rpc('create_branch', {
      p_name: input.name,
      p_org_type: input.organizationType ?? 'school',
      p_address: input.address ?? null,
      p_contact_phone: input.contactPhone ?? null,
      p_contact_email: input.contactEmail ?? null,
      p_description: input.description ?? null,
    });
    if (error) throw rpcError(error);
    return json(request, { branch: data });
  } catch (error) {
    return handleError(request, error);
  }
}
