import { createClient, type SupabaseClient, type User } from '@supabase/supabase-js';
import { getSupabaseAdminConfig, getSupabasePublicConfig } from './env';
import { ApiError } from './http';

let adminClient: SupabaseClient | null = null;

/** Service-role client. Bypasses RLS: only use it for work no user could do. */
export function getAdmin(): SupabaseClient {
  if (!adminClient) {
    const { url, serviceRoleKey } = getSupabaseAdminConfig();
    adminClient = createClient(url, serviceRoleKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
  }
  return adminClient;
}

/** Client that acts as the signed-in user, so RLS and auth.uid() apply. */
export function getUserClient(accessToken: string): SupabaseClient {
  const { url, anonKey } = getSupabasePublicConfig();
  return createClient(url, anonKey, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { headers: { Authorization: `Bearer ${accessToken}` } },
  });
}

export interface AuthenticatedRequest {
  user: User;
  client: SupabaseClient;
}

/**
 * Resolves the caller from the `Authorization: Bearer <supabase access token>`
 * header. The user id always comes from the verified token, never the body.
 */
export async function requireUser(request: Request): Promise<AuthenticatedRequest> {
  const header = request.headers.get('authorization') ?? '';
  const match = /^Bearer\s+(.+)$/i.exec(header);
  if (!match) {
    throw new ApiError(401, 'Sign in required.');
  }
  const token = match[1].trim();
  const { data, error } = await getAdmin().auth.getUser(token);
  if (error || !data.user) {
    throw new ApiError(401, 'Your session has expired. Please sign in again.');
  }
  return { user: data.user, client: getUserClient(token) };
}

/** Maps errors raised by our SQL functions (see migration 00015) to HTTP. */
export function rpcError(error: { code?: string; message: string }): ApiError {
  const status =
    error.code === '42501' ? 403
    : error.code === 'P0002' ? 404
    : error.code === '23505' ? 409
    : error.code === '22023' || error.code === '23514' ? 400
    : error.code === 'PGRST202' ? 503
    : 500;
  const message =
    status === 503
      ? 'The database is missing the latest migration (00015_production_hardening.sql).'
      : status === 500
        ? 'Unexpected database error. Please try again.'
        : error.message;
  if (status >= 500) console.error('[api] RPC error', error);
  return new ApiError(status, message);
}
