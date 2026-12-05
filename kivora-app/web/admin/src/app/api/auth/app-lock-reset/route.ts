import { requestAppLockReset } from '@/lib/server/email-verification';
import { ApiError, handleError, json, preflight } from '@/lib/server/http';
import { requireUser } from '@/lib/server/supabase';

export const runtime = 'nodejs';
export const OPTIONS = preflight;

/** Emails a single-use code to the signed-in user's own address. */
export async function POST(request: Request) {
  try {
    const { user } = await requireUser(request);
    if (!user.email) throw new ApiError(400, 'Your account has no email address.');
    await requestAppLockReset(user.id, user.email);
    return json(request, { message: 'We sent a 6-digit code to your email address.' });
  } catch (error) {
    return handleError(request, error);
  }
}
