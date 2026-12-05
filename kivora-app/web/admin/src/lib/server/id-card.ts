import { createHmac, timingSafeEqual } from 'node:crypto';
import { getIdCardSecret } from './env';

// Digital ID QR tokens. The token carries only opaque ids and timestamps, never
// a name, email or member ID: whoever scans it must call /api/id/verify, which
// checks the signature and the scanner's own rights before showing anything.
//   kv1.<base64url(JSON payload)>.<base64url(HMAC-SHA256)>

export const ID_TOKEN_TTL_SECONDS = 24 * 60 * 60;

export interface IdTokenPayload {
  /** user id */
  sub: string;
  /** branch id the card was issued for */
  bid: string;
  /** issued at, unix seconds */
  iat: number;
  /** expires at, unix seconds */
  exp: number;
}

const b64 = (buf: Buffer) => buf.toString('base64url');

function sign(data: string, secret: string): Buffer {
  return createHmac('sha256', `kivora-id-card:${secret}`).update(data).digest();
}

export function signIdToken(userId: string, branchId: string, now = Date.now(), secret = getIdCardSecret()): string {
  const iat = Math.floor(now / 1000);
  const payload: IdTokenPayload = { sub: userId, bid: branchId, iat, exp: iat + ID_TOKEN_TTL_SECONDS };
  const body = b64(Buffer.from(JSON.stringify(payload)));
  return `kv1.${body}.${b64(sign(body, secret))}`;
}

export type IdTokenCheck =
  | { ok: true; payload: IdTokenPayload }
  | { ok: false; reason: 'malformed' | 'bad_signature' | 'expired' };

export function verifyIdToken(token: string, now = Date.now(), secret = getIdCardSecret()): IdTokenCheck {
  const parts = token.trim().split('.');
  if (parts.length !== 3 || parts[0] !== 'kv1') return { ok: false, reason: 'malformed' };
  const [, body, sig] = parts;
  let given: Buffer;
  try {
    given = Buffer.from(sig, 'base64url');
  } catch {
    return { ok: false, reason: 'malformed' };
  }
  const expected = sign(body, secret);
  if (given.length !== expected.length || !timingSafeEqual(given, expected)) {
    return { ok: false, reason: 'bad_signature' };
  }
  let payload: IdTokenPayload;
  try {
    payload = JSON.parse(Buffer.from(body, 'base64url').toString('utf8'));
  } catch {
    return { ok: false, reason: 'malformed' };
  }
  if (typeof payload.sub !== 'string' || typeof payload.bid !== 'string' || typeof payload.exp !== 'number') {
    return { ok: false, reason: 'malformed' };
  }
  if (payload.exp * 1000 < now) return { ok: false, reason: 'expired' };
  return { ok: true, payload };
}
