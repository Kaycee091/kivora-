import { confirmPasswordReset, parseBody, resetConfirmSchema } from '@/lib/server/email-verification';
import { handleError, json, preflight, readJson } from '@/lib/server/http';

export const runtime = 'nodejs';
export const OPTIONS = preflight;

export async function POST(request: Request) {
  try {
    const { email, code, newPassword } = parseBody(resetConfirmSchema, await readJson(request));
    await confirmPasswordReset(email, code, newPassword);
    return json(request, { message: 'Your password has been updated. You can now sign in.', email });
  } catch (error) {
    return handleError(request, error);
  }
}
