import { createVerify, generateKeyPairSync } from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import {
  buildAssertion,
  buildMessage,
  isDeadTokenResponse,
  loadServiceAccount,
  type ClaimedNotification,
} from '../../src/lib/server/push';

const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
const sa = {
  type: 'service_account',
  project_id: 'demo-project',
  client_email: 'sender@demo-project.iam.gserviceaccount.com',
  private_key: privateKey.export({ type: 'pkcs8', format: 'pem' }).toString(),
};

const notification: ClaimedNotification = {
  notification_id: 'n-1',
  recipient_id: 'u-1',
  kind: 'announcement',
  push_title: 'Exam timetable',
  push_body: 'The exam timetable is out.',
  payload: { announcement_id: 'a-9', count: 3, nested: { x: 1 }, empty: null },
  tokens: ['t1'],
};

describe('push notifications', () => {
  it('builds an FCM message with string-only data', () => {
    const m = buildMessage(notification, 'device-token').message;
    expect(m.token).toBe('device-token');
    expect(m.notification).toEqual({ title: 'Exam timetable', body: 'The exam timetable is out.' });
    expect(m.data).toEqual({
      notification_id: 'n-1',
      category: 'announcement',
      announcement_id: 'a-9',
      count: '3',
      nested: '{"x":1}',
    });
    expect(Object.values(m.data).every((v) => typeof v === 'string')).toBe(true);
    expect(m.android.priority).toBe('HIGH');
  });

  it('does not let the payload overwrite the notification id or category', () => {
    const m = buildMessage({ ...notification, payload: { notification_id: 'evil', category: 'x' } }, 't').message;
    expect(m.data.notification_id).toBe('n-1');
    expect(m.data.category).toBe('announcement');
  });

  it('shortens very long text', () => {
    const m = buildMessage({ ...notification, push_title: 'a'.repeat(500), push_body: 'b'.repeat(5000) }, 't').message;
    expect(m.notification.title.length).toBe(120);
    expect(m.notification.body.length).toBe(400);
  });

  it('recognises tokens that will never work again', () => {
    expect(isDeadTokenResponse(404, null)).toBe(true);
    expect(isDeadTokenResponse(400, { error: { status: 'INVALID_ARGUMENT', details: [{ errorCode: 'UNREGISTERED' }] } })).toBe(true);
    expect(isDeadTokenResponse(500, { error: { status: 'INTERNAL' } })).toBe(false);
    expect(isDeadTokenResponse(429, { error: { status: 'RESOURCE_EXHAUSTED', details: [{ errorCode: 'QUOTA_EXCEEDED' }] } })).toBe(false);
  });

  it('signs the Google token request with the service account key', () => {
    const jwt = buildAssertion(sa, 1_700_000_000);
    const [h, c, s] = jwt.split('.');
    const claims = JSON.parse(Buffer.from(c, 'base64url').toString());
    expect(claims).toMatchObject({
      iss: sa.client_email,
      scope: 'https://www.googleapis.com/auth/firebase.messaging',
      aud: 'https://oauth2.googleapis.com/token',
      iat: 1_700_000_000,
      exp: 1_700_003_600,
    });
    const v = createVerify('RSA-SHA256');
    v.update(`${h}.${c}`);
    expect(v.verify(publicKey, Buffer.from(s, 'base64url'))).toBe(true);
  });

  it('is off when no service account is configured', () => {
    expect(loadServiceAccount({})).toBeNull();
  });

  it('reads the service account from a file or base64', () => {
    const file = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'kivora-push-')), 'sa.json');
    fs.writeFileSync(file, JSON.stringify(sa));
    expect(loadServiceAccount({ FIREBASE_SERVICE_ACCOUNT_FILE: file })?.project_id).toBe('demo-project');
    const b64 = Buffer.from(JSON.stringify(sa)).toString('base64');
    expect(loadServiceAccount({ FIREBASE_SERVICE_ACCOUNT_JSON: b64 })?.client_email).toBe(sa.client_email);
  });

  it('rejects the app config file (google-services.json) used by mistake', () => {
    const appConfig = { project_info: { project_id: 'demo-project' }, client: [] };
    expect(() => loadServiceAccount({ FIREBASE_SERVICE_ACCOUNT_JSON: JSON.stringify(appConfig) })).toThrow(
      /missing project_id, client_email or private_key/,
    );
  });
});
