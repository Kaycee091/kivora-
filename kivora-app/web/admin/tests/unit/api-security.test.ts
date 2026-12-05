import { describe, expect, it } from 'vitest';
import { ApiError, preflight } from '../../src/lib/server/http';
import { escapeHtml, membershipDecisionEmail } from '../../src/lib/server/mailer';
import { requireUser, rpcError } from '../../src/lib/server/supabase';

describe('requireUser', () => {
  it('rejects requests without a bearer token before contacting Supabase', async () => {
    const request = new Request('http://localhost/api/branches/create', { method: 'POST' });
    await expect(requireUser(request)).rejects.toMatchObject({ status: 401 });
  });

  it('rejects malformed authorization headers', async () => {
    const request = new Request('http://localhost/api/membership/review', {
      method: 'POST',
      headers: { Authorization: 'Basic abc' },
    });
    await expect(requireUser(request)).rejects.toBeInstanceOf(ApiError);
  });
});

describe('rpcError', () => {
  it.each([
    ['42501', 403],
    ['P0002', 404],
    ['23505', 409],
    ['22023', 400],
    ['PGRST202', 503],
    ['XX000', 500],
  ])('maps SQLSTATE %s to HTTP %i', (code, status) => {
    expect(rpcError({ code, message: 'boom' }).status).toBe(status);
  });

  it('passes on user-facing messages but hides internal ones', () => {
    expect(rpcError({ code: '42501', message: 'Only a manager can review.' }).message).toBe('Only a manager can review.');
    expect(rpcError({ code: 'XX000', message: 'relation x does not exist' }).message).not.toContain('relation');
  });
});

describe('email templates', () => {
  it('escapes HTML in user-supplied text', () => {
    expect(escapeHtml(`<a href="x">'&'</a>`)).toBe('&lt;a href=&quot;x&quot;&gt;&#39;&amp;&#39;&lt;/a&gt;');
  });

  it('does not let a branch name or note inject markup or headers', () => {
    const mail = membershipDecisionEmail('rejected', 'Evil <script>alert(1)</script>\r\nBcc: x@y.z', '<img src=x onerror=alert(1)>');
    expect(mail.html).not.toContain('<script>');
    expect(mail.html).not.toContain('<img');
    expect(mail.subject).not.toMatch(/[\r\n]/);
  });

  it('describes each decision', () => {
    expect(membershipDecisionEmail('approved', 'North').text).toContain('You are now a member of North');
    expect(membershipDecisionEmail('needs_information', 'North').subject).toContain('More information needed');
  });
});

describe('CORS preflight', () => {
  it('allows the Authorization header for configured origins', () => {
    process.env.CORS_ALLOWED_ORIGINS = 'http://localhost:5000';
    const response = preflight(new Request('http://localhost/api/x', { headers: { origin: 'http://localhost:5000' } }));
    expect(response.headers.get('Access-Control-Allow-Headers')).toContain('Authorization');
  });

  it('sends no CORS headers to unknown origins', () => {
    process.env.CORS_ALLOWED_ORIGINS = 'http://localhost:5000';
    const response = preflight(new Request('http://localhost/api/x', { headers: { origin: 'https://evil.example' } }));
    expect(response.headers.get('Access-Control-Allow-Origin')).toBeNull();
  });
});
