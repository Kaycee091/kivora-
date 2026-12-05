import { z } from 'zod';
import { getOtpSecret } from './env';
import { ApiError } from './http';
import { appLockResetEmail, passwordResetEmail, sendEmail, verificationEmail, welcomeEmail } from './mailer';
import {
  OTP_EXPIRY_MINUTES,
  OTP_MAX_ATTEMPTS,
  generateOtp,
  hashOtp,
  otpMatches,
  secondsUntilResendAllowed,
} from './otp';
import { getAdmin } from './supabase';

// Accounts are created through the admin API, which never sends email, so all
// verification and password-reset mail goes out through Brevo via sendEmail().
// Sign-up and password-reset codes are stored separately (purpose column), so a
// code issued for one flow can never be used for the other.

const CODES_TABLE = 'email_verification_codes';
type Purpose = 'signup' | 'password_reset' | 'app_lock_reset';

const emailSchema = z.string().trim().toLowerCase().email('Please enter a valid email address.').max(254);
const codeSchema = z.string().trim().regex(/^\d{6}$/, 'The code must be exactly 6 digits.');
const passwordSchema = z
  .string()
  .min(8, 'Password must be at least 8 characters.')
  .max(72, 'Password must be at most 72 characters.');

export const registerSchema = z.object({
  email: emailSchema,
  password: passwordSchema,
  fullName: z.string().trim().min(1, 'Full name is required.').max(120),
});
export const resendSchema = z.object({ email: emailSchema });
export const verifySchema = z.object({ email: emailSchema, code: codeSchema });
export const resetRequestSchema = z.object({ email: emailSchema });
export const resetConfirmSchema = z.object({ email: emailSchema, code: codeSchema, newPassword: passwordSchema });
export const appLockConfirmSchema = z.object({ code: codeSchema });

export function parseBody<T>(schema: z.ZodType<T>, body: unknown): T {
  const result = schema.safeParse(body);
  if (!result.success) {
    throw new ApiError(400, result.error.issues[0]?.message ?? 'Invalid request.');
  }
  return result.data;
}

async function findAuthUser(email: string): Promise<{ id: string; confirmed: boolean } | null> {
  const { data, error } = await getAdmin().rpc('get_auth_user_by_email', { p_email: email });
  if (error) throw new Error(`get_auth_user_by_email failed: ${error.message}`);
  const row = Array.isArray(data) ? data[0] : null;
  return row ? { id: row.id, confirmed: row.email_confirmed_at != null } : null;
}

function authApiError(error: { message: string; status?: number }): Error {
  if (error.status && error.status >= 400 && error.status < 500) {
    return new ApiError(400, error.message);
  }
  return new Error(`Supabase admin auth error: ${error.message}`);
}

async function issueCode(
  email: string,
  userId: string,
  purpose: Purpose,
  { skipIfCoolingDown }: { skipIfCoolingDown: boolean },
) {
  const admin = getAdmin();
  const { data: existing, error: readError } = await admin
    .from(CODES_TABLE)
    .select('last_sent_at')
    .eq('email', email)
    .eq('purpose', purpose)
    .maybeSingle();
  if (readError) throw new Error(`Reading ${CODES_TABLE} failed: ${readError.message}`);

  if (existing) {
    const wait = secondsUntilResendAllowed(new Date(existing.last_sent_at));
    if (wait > 0) {
      if (skipIfCoolingDown) return;
      throw new ApiError(429, `Please wait ${wait}s before requesting a new code.`, { retryAfterSeconds: wait });
    }
  }

  const code = generateOtp();
  const now = new Date();
  const { error: writeError } = await admin.from(CODES_TABLE).upsert(
    {
      email,
      purpose,
      user_id: userId,
      code_hash: hashOtp(`${purpose}:${email}`, code, getOtpSecret()),
      expires_at: new Date(now.getTime() + OTP_EXPIRY_MINUTES * 60_000).toISOString(),
      attempts: 0,
      last_sent_at: now.toISOString(),
    },
    { onConflict: 'email,purpose' },
  );
  if (writeError) throw new Error(`Writing ${CODES_TABLE} failed: ${writeError.message}`);

  try {
    const content = purpose === 'signup'
      ? verificationEmail(code, OTP_EXPIRY_MINUTES)
      : purpose === 'app_lock_reset'
        ? appLockResetEmail(code, OTP_EXPIRY_MINUTES)
        : passwordResetEmail(code, OTP_EXPIRY_MINUTES);
    await sendEmail({ to: email, ...content });
  } catch (error) {
    console.error('[email] Brevo SMTP send failed', error);
    // Drop the unsent code so the cooldown doesn't block an immediate retry.
    await admin.from(CODES_TABLE).delete().eq('email', email).eq('purpose', purpose);
    throw new ApiError(502, 'We could not send the email. Please try again shortly.');
  }
}

/** Checks a code and consumes it on success. Returns the user id it was issued for. */
async function consumeCode(email: string, code: string, purpose: Purpose): Promise<string> {
  const admin = getAdmin();
  const { data: row, error } = await admin
    .from(CODES_TABLE)
    .select('user_id, code_hash, expires_at, attempts')
    .eq('email', email)
    .eq('purpose', purpose)
    .maybeSingle();
  if (error) throw new Error(`Reading ${CODES_TABLE} failed: ${error.message}`);

  if (!row) throw new ApiError(400, 'No active code for this email. Please request a new one.');
  if (row.attempts >= OTP_MAX_ATTEMPTS) {
    throw new ApiError(429, 'Too many incorrect attempts. Please request a new code.');
  }
  if (new Date(row.expires_at).getTime() < Date.now()) {
    throw new ApiError(400, 'This code has expired. Please request a new one.');
  }

  if (!otpMatches(`${purpose}:${email}`, code, row.code_hash, getOtpSecret())) {
    await admin
      .from(CODES_TABLE)
      .update({ attempts: row.attempts + 1 })
      .eq('email', email)
      .eq('purpose', purpose);
    const remaining = OTP_MAX_ATTEMPTS - row.attempts - 1;
    throw new ApiError(
      400,
      remaining > 0
        ? `Incorrect code. ${remaining} attempt${remaining === 1 ? '' : 's'} left.`
        : 'Too many incorrect attempts. Please request a new code.',
    );
  }

  await admin.from(CODES_TABLE).delete().eq('email', email).eq('purpose', purpose);
  return row.user_id as string;
}

export async function registerAccount(input: z.infer<typeof registerSchema>) {
  const admin = getAdmin();
  const existing = await findAuthUser(input.email);

  if (existing?.confirmed) {
    throw new ApiError(409, 'An account with this email already exists. Please sign in.');
  }

  let userId: string;
  if (existing) {
    // Unverified account re-registering: take the latest password and name.
    const { error } = await admin.auth.admin.updateUserById(existing.id, {
      password: input.password,
      user_metadata: { full_name: input.fullName },
    });
    if (error) throw authApiError(error);
    userId = existing.id;
  } else {
    const { data, error } = await admin.auth.admin.createUser({
      email: input.email,
      password: input.password,
      email_confirm: false,
      user_metadata: { full_name: input.fullName },
    });
    if (error) throw authApiError(error);
    userId = data.user.id;
  }

  await issueCode(input.email, userId, 'signup', { skipIfCoolingDown: true });
}

export async function resendCode(email: string) {
  const user = await findAuthUser(email);
  if (!user) throw new ApiError(404, 'No account found for this email. Please register first.');
  if (user.confirmed) throw new ApiError(409, 'This email is already verified. Please sign in.');
  await issueCode(email, user.id, 'signup', { skipIfCoolingDown: false });
}

export async function verifyCode(email: string, code: string) {
  const userId = await consumeCode(email, code, 'signup');
  const { data, error } = await getAdmin().auth.admin.updateUserById(userId, { email_confirm: true });
  if (error) throw authApiError(error);
  // Best effort: the account is verified whether or not the welcome email goes out.
  try {
    const name = (data?.user?.user_metadata as { full_name?: string } | undefined)?.full_name;
    await sendEmail({ to: email, ...welcomeEmail(name) });
  } catch (mailError) {
    console.error('[email] welcome email failed', mailError);
  }
}

/**
 * App-lock PIN recovery. The PIN itself never leaves the device; the server only
 * proves the person at the device can read the account's inbox. The code is
 * single-use, expires after OTP_EXPIRY_MINUTES and allows OTP_MAX_ATTEMPTS tries.
 */
export async function requestAppLockReset(userId: string, email: string) {
  await issueCode(email.toLowerCase(), userId, 'app_lock_reset', { skipIfCoolingDown: false });
}

export async function confirmAppLockReset(userId: string, email: string, code: string) {
  const owner = await consumeCode(email.toLowerCase(), code, 'app_lock_reset');
  if (owner !== userId) throw new ApiError(400, 'This code was not issued for your account.');
}

/** Always resolves the same way whether or not the account exists (no enumeration). */
export async function requestPasswordReset(email: string) {
  const user = await findAuthUser(email);
  if (!user) return;
  try {
    await issueCode(email, user.id, 'password_reset', { skipIfCoolingDown: true });
  } catch (error) {
    // Hide delivery details from the caller, but keep them in the server log.
    if (error instanceof ApiError && error.status === 502) return;
    throw error;
  }
}

export async function confirmPasswordReset(email: string, code: string, newPassword: string) {
  const userId = await consumeCode(email, code, 'password_reset');
  // Receiving the code proves the user controls this inbox, so confirm it too.
  const { error } = await getAdmin().auth.admin.updateUserById(userId, {
    password: newPassword,
    email_confirm: true,
  });
  if (error) throw authApiError(error);
}
