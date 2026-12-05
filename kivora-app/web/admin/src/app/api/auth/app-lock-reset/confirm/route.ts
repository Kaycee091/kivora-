import { appLockConfirmSchema, confirmAppLockReset, parseBody } from '@/lib/server/email-verification';
import { ApiError, handleError, json, preflight, readJson } from '@/lib/server/http';
import { requireUser } from '@/lib/server/supabase';

export const runtime = 'nodejs';
export const OPTIONS = preflight;

export async function POST(request: Request) {
  try {
    const { user } = await requireUser(request);
    if (!user.email) throw new ApiError(400, 'Your account has no email address.');
    const { code } = parseBody(appLockConfirmSchema, await readJson(request));
    await confirmAppLockReset(user.id, user.email, code);
    return json(request, { verified: true, message: 'Code accepted. Choose a new PIN.' });
  } catch (error) {
    return handleError(request, error);
  }
}
