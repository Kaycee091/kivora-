// Who may use the Kivora web admin. The list lives in the server environment
// (KIVORA_ADMIN_EMAILS, comma separated), never in the browser. Every admin API
// call checks it again from the verified Supabase session.
import type { User } from '@supabase/supabase-js';
import { ApiError } from './http';
import { requireUser } from './supabase';

export function adminEmails(): string[] {
  return (process.env.KIVORA_ADMIN_EMAILS || '')
    .split(',')
    .map((e) => e.trim().toLowerCase())
    .filter(Boolean);
}

export function isWebAdmin(user: Pick<User, 'email' | 'email_confirmed_at'>): boolean {
  const email = user.email?.trim().toLowerCase();
  // An unconfirmed address could belong to anyone, so it never counts.
  return !!email && !!user.email_confirmed_at && adminEmails().includes(email);
}

export async function requireAdmin(request: Request): Promise<User> {
  const { user } = await requireUser(request);
  if (adminEmails().length === 0) {
    throw new ApiError(503, 'No web administrators are set up. Add KIVORA_ADMIN_EMAILS on the server.');
  }
  if (!isWebAdmin(user)) {
    throw new ApiError(403, 'This account is not a Kivora web administrator.');
  }
  return user;
}
