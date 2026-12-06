import { createClient } from '@supabase/supabase-js';

// Browser client for signing in only. It uses the public (anon) key; all admin
// data comes from the server's /api/admin routes, which check the session.
const supabaseUrl = process.env.NEXT_PUBLIC_SUPABASE_URL || '';
const supabaseAnonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY || '';

export const supabaseConfigured = Boolean(supabaseUrl && supabaseAnonKey);

export const supabase = createClient(supabaseUrl || 'https://not-configured.invalid', supabaseAnonKey || 'not-configured', {
  auth: { persistSession: true, autoRefreshToken: true, storageKey: 'kivora-web-admin' },
});
