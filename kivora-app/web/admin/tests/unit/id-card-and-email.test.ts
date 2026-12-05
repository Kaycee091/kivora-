import { describe, expect, it } from 'vitest';
import { ID_TOKEN_TTL_SECONDS, signIdToken, verifyIdToken } from '../../src/lib/server/id-card';
import {
  appLockResetEmail,
  membershipDecisionEmail,
  passwordResetEmail,
  verificationEmail,
  welcomeEmail,
} from '../../src/lib/server/mailer';

const USER = '11111111-1111-1111-1111-111111111111';
const BRANCH = '22222222-2222-2222-2222-222222222222';
const SECRET = 'test-secret';

describe('digital ID tokens', () => {
  it('round-trips a signed token', () => {
    const now = Date.UTC(2026, 11, 4);
    const token = signIdToken(USER, BRANCH, now, SECRET);
    const check = verifyIdToken(token, now + 1000, SECRET);
    expect(check).toMatchObject({ ok: true, payload: { sub: USER, bid: BRANCH } });
  });

  it('carries no personal data', () => {
    const token = signIdToken(USER, BRANCH, Date.now(), SECRET);
    const payload = JSON.parse(Buffer.from(token.split('.')[1], 'base64url').toString());
    expect(Object.keys(payload).sort()).toEqual(['bid', 'exp', 'iat', 'sub']);
  });

  it('rejects tampering, other secrets, garbage and expiry', () => {
    const now = Date.now();
    const token = signIdToken(USER, BRANCH, now, SECRET);
    const [v, body, sig] = token.split('.');
    const forged = Buffer.from(JSON.stringify({ sub: 'x', bid: BRANCH, iat: 1, exp: 9e9 })).toString('base64url');
    expect(verifyIdToken(`${v}.${forged}.${sig}`, now, SECRET)).toEqual({ ok: false, reason: 'bad_signature' });
    expect(verifyIdToken(token, now, 'other')).toEqual({ ok: false, reason: 'bad_signature' });
    expect(verifyIdToken('hello', now, SECRET)).toEqual({ ok: false, reason: 'malformed' });
    expect(verifyIdToken(`${v}.${body}`, now, SECRET)).toEqual({ ok: false, reason: 'malformed' });
    expect(verifyIdToken(token, now + (ID_TOKEN_TTL_SECONDS + 1) * 1000, SECRET)).toEqual({ ok: false, reason: 'expired' });
  });
});

describe('branded emails', () => {
  const all = [
    verificationEmail('123456', 10),
    passwordResetEmail('654321', 10),
    appLockResetEmail('111222', 10),
    welcomeEmail('Ada'),
    membershipDecisionEmail('approved', 'North'),
  ];

  it('every email has a subject, plain-text part and the Kivora layout', () => {
    for (const mail of all) {
      expect(mail.subject).toMatch(/Kivora/);
      expect(mail.text.length).toBeGreaterThan(20);
      expect(mail.html).toContain('<!DOCTYPE html>');
      expect(mail.html).toContain('Kivora');
    }
  });

  it('code emails show the code, its expiry and single use', () => {
    const mail = appLockResetEmail('111222', 10);
    expect(mail.html).toContain('111222');
    expect(mail.text).toContain('expires in 10 minutes and can be used once');
    expect(mail.subject).toContain('PIN');
  });

  it('escapes names in the welcome email', () => {
    const mail = welcomeEmail('<b>Eve</b>\r\nBcc: x');
    expect(mail.html).not.toContain('<b>Eve</b>');
    expect(mail.subject).not.toMatch(/[\r\n]/);
  });
});
