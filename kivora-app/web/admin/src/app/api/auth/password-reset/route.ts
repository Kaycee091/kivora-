import { parseBody, requestPasswordReset, resetRequestSchema } from '@/lib/server/email-verification';
import { handleError, json, preflight, readJson } from '@/lib/server/http';

export const runtime = 'nodejs';
export const OPTIONS = preflight;

export async function POST(request: Request) {
  try {
    const { email } = parseBody(resetRequestSchema, await readJson(request));
    await requestPasswordReset(email);
    // Same answer whether or not the account exists, so emails can't be probed.
    return json(request, {
      message: 'If an account exists for that email, a reset code is on its way.',
      email,
    });
  } catch (error) {
    return handleError(request, error);
  }
}
