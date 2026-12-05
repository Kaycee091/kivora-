// Server-only: sends phone push notifications through Firebase Cloud Messaging
// (HTTP v1 API) for new rows in public.notifications.
//
// Configuration (server environment only, never the app):
//   FIREBASE_SERVICE_ACCOUNT_FILE  absolute path to the service account JSON
//   FIREBASE_SERVICE_ACCOUNT_JSON  or the JSON itself (raw or base64)
//   PUSH_POLL_SECONDS              how often to look for new notifications (default 5)
// Without a service account the worker does not start and nothing else changes.

import { createSign } from 'node:crypto';
import fs from 'node:fs';
import { getAdmin } from './supabase';

export interface ServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
  token_uri?: string;
}

export interface ClaimedNotification {
  notification_id: string;
  recipient_id: string;
  kind: string;
  push_title: string;
  push_body: string;
  payload: Record<string, unknown> | null;
  tokens: string[];
}

export type SendResult = 'sent' | 'invalid-token' | 'failed';

const GOOGLE_TOKEN_URI = 'https://oauth2.googleapis.com/token';
const FCM_SCOPE = 'https://www.googleapis.com/auth/firebase.messaging';

function parseServiceAccount(raw: string): ServiceAccount {
  const text = raw.trim().startsWith('{') ? raw : Buffer.from(raw, 'base64').toString('utf8');
  const json = JSON.parse(text);
  if (json.type && json.type !== 'service_account') {
    throw new Error('The Firebase file is not a service account key (expected "type": "service_account").');
  }
  if (!json.project_id || !json.client_email || !json.private_key) {
    throw new Error('The Firebase service account is missing project_id, client_email or private_key.');
  }
  return json as ServiceAccount;
}

/** Reads the service account from the environment, or null when push is not configured. */
export function loadServiceAccount(env: Record<string, string | undefined> = process.env): ServiceAccount | null {
  const file = env.FIREBASE_SERVICE_ACCOUNT_FILE?.trim();
  if (file) return parseServiceAccount(fs.readFileSync(file, 'utf8'));
  const inline = env.FIREBASE_SERVICE_ACCOUNT_JSON?.trim();
  if (inline) return parseServiceAccount(inline);
  return null;
}

const b64url = (input: string | Buffer) => Buffer.from(input).toString('base64url');

/** Signed JWT used to obtain an OAuth access token for FCM. */
export function buildAssertion(sa: ServiceAccount, nowSeconds = Math.floor(Date.now() / 1000)): string {
  const header = b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claims = b64url(
    JSON.stringify({
      iss: sa.client_email,
      scope: FCM_SCOPE,
      aud: sa.token_uri || GOOGLE_TOKEN_URI,
      iat: nowSeconds,
      exp: nowSeconds + 3600,
    }),
  );
  const signer = createSign('RSA-SHA256');
  signer.update(`${header}.${claims}`);
  return `${header}.${claims}.${signer.sign(sa.private_key).toString('base64url')}`;
}

let cachedToken: { value: string; expiresAt: number } | null = null;

async function accessToken(sa: ServiceAccount): Promise<string> {
  if (cachedToken && cachedToken.expiresAt > Date.now() + 60_000) return cachedToken.value;
  const res = await fetch(sa.token_uri || GOOGLE_TOKEN_URI, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: buildAssertion(sa),
    }),
  });
  if (!res.ok) throw new Error(`Google token request failed (${res.status})`);
  const json = (await res.json()) as { access_token: string; expires_in: number };
  cachedToken = { value: json.access_token, expiresAt: Date.now() + json.expires_in * 1000 };
  return json.access_token;
}

const clip = (s: string, max: number) => (s.length > max ? `${s.slice(0, max - 1)}…` : s);

/** The FCM message for one notification and one device. Data values must be strings. */
export function buildMessage(n: ClaimedNotification, token: string) {
  const data: Record<string, string> = { notification_id: n.notification_id, category: n.kind };
  for (const [k, v] of Object.entries(n.payload ?? {})) {
    if (v === null || v === undefined || k in data) continue;
    data[k] = clip(typeof v === 'string' ? v : JSON.stringify(v), 500);
  }
  return {
    message: {
      token,
      notification: { title: clip(n.push_title || 'Kivora', 120), body: clip(n.push_body || '', 400) },
      data,
      android: { priority: 'HIGH', notification: { tag: n.notification_id } },
      apns: { payload: { aps: { sound: 'default' } } },
    },
  };
}

/** True when FCM says the token will never work again, so it should be forgotten. */
export function isDeadTokenResponse(status: number, body: unknown): boolean {
  if (status === 404) return true;
  const err = (body as { error?: { status?: string; details?: { errorCode?: string }[] } })?.error;
  const codes = (err?.details ?? []).map((d) => d.errorCode);
  return codes.includes('UNREGISTERED') || (status === 400 && err?.status === 'INVALID_ARGUMENT' && codes.includes('INVALID_ARGUMENT'));
}

async function sendOne(sa: ServiceAccount, n: ClaimedNotification, token: string): Promise<SendResult> {
  const res = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${await accessToken(sa)}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(buildMessage(n, token)),
  });
  if (res.ok) return 'sent';
  const body = await res.json().catch(() => null);
  return isDeadTokenResponse(res.status, body) ? 'invalid-token' : 'failed';
}

export interface DispatchStats {
  notifications: number;
  sent: number;
  failed: number;
  removedTokens: number;
}

/** Claims new notifications once and pushes each to the recipient's devices. */
export async function dispatchOnce(sa: ServiceAccount): Promise<DispatchStats> {
  const admin = getAdmin();
  const { data, error } = await admin.rpc('claim_push_notifications', { p_limit: 100 });
  if (error) throw new Error(`claim_push_notifications: ${error.message}`);
  const rows = (data ?? []) as ClaimedNotification[];
  const stats: DispatchStats = { notifications: rows.length, sent: 0, failed: 0, removedTokens: 0 };
  const dead: string[] = [];
  for (const n of rows) {
    const results = await Promise.all(
      (n.tokens ?? []).map((t) => sendOne(sa, n, t).catch((): SendResult => 'failed')),
    );
    results.forEach((r, i) => {
      if (r === 'sent') stats.sent++;
      else if (r === 'invalid-token') dead.push(n.tokens[i]);
      else stats.failed++;
    });
  }
  if (dead.length) {
    const { error: delError } = await admin.from('push_tokens').delete().in('token', dead);
    if (!delError) stats.removedTokens = dead.length;
  }
  return stats;
}

interface WorkerState {
  started: boolean;
  configured: boolean;
  lastRunAt: string | null;
  lastError: string | null;
  totals: DispatchStats;
}

// Kept on globalThis: Next.js bundles the start-up hook and the API routes
// separately, so a plain module variable would not be shared between them.
const holder = globalThis as typeof globalThis & { __kivoraPush?: WorkerState };
const state: WorkerState = (holder.__kivoraPush ??= {
  started: false,
  configured: false,
  lastRunAt: null,
  lastError: null,
  totals: { notifications: 0, sent: 0, failed: 0, removedTokens: 0 },
});

/** Status without secrets, for /api/push/status. */
export function pushStatus() {
  return { ...state, totals: { ...state.totals } };
}

/** Starts the background sender once per server process. */
export function startPushWorker(): void {
  if (state.started) return;
  state.started = true;
  let sa: ServiceAccount | null;
  try {
    sa = loadServiceAccount();
  } catch (e) {
    state.lastError = (e as Error).message;
    console.error('[push] Firebase service account could not be read:', state.lastError);
    return;
  }
  if (!sa) {
    console.log('[push] FIREBASE_SERVICE_ACCOUNT_FILE is not set: phone push notifications are off.');
    return;
  }
  state.configured = true;
  const account = sa;
  const every = Math.max(2, Number(process.env.PUSH_POLL_SECONDS || 5)) * 1000;
  let running = false;
  let pauseUntil = 0;
  console.log(`[push] Sending push notifications for Firebase project ${account.project_id} (checking every ${every / 1000}s).`);
  setInterval(async () => {
    if (running || Date.now() < pauseUntil) return;
    running = true;
    try {
      const s = await dispatchOnce(account);
      state.lastRunAt = new Date().toISOString();
      state.lastError = null;
      for (const k of Object.keys(s) as (keyof DispatchStats)[]) state.totals[k] += s[k];
      if (s.notifications) console.log(`[push] ${s.notifications} notification(s): ${s.sent} sent, ${s.failed} failed, ${s.removedTokens} old device(s) removed.`);
    } catch (e) {
      const msg = (e as Error).message;
      if (msg !== state.lastError) console.error('[push]', msg);
      state.lastError = msg;
      pauseUntil = Date.now() + 60_000; // e.g. migration 00018 not applied yet
    } finally {
      running = false;
    }
  }, every).unref?.();
}
