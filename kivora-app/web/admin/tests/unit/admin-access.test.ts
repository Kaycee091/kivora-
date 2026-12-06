import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

// Who the bearer token belongs to (stands in for Supabase's token check).
const auth = vi.hoisted(() => ({
  user: null as null | { id: string; email: string; email_confirmed_at: string | null; user_metadata?: Record<string, unknown> },
}));
// Records whether any admin data was read.
const data = vi.hoisted(() => ({ calls: [] as string[] }));

vi.mock('../../src/lib/server/supabase', async () => {
  const { ApiError } = await import('../../src/lib/server/http');
  return {
    requireUser: async (request: Request) => {
      if (!request.headers.get('authorization')) throw new ApiError(401, 'Sign in required.');
      if (!auth.user) throw new ApiError(401, 'Your session has expired. Please sign in again.');
      return { user: auth.user, client: {} };
    },
    getAdmin: () => {
      throw new Error('admin client must not be used in this test');
    },
  };
});

vi.mock('../../src/lib/server/admin-data', () => ({
  REQUEST_FILTERS: ['open', 'approved', 'rejected', 'cancelled', 'all'],
  loadDashboard: async () => (data.calls.push('dashboard'), { totals: {} }),
  listUsers: async (o: unknown) => (data.calls.push(`users:${JSON.stringify(o)}`), { users: [] }),
  userDetail: async (id: string) => (data.calls.push(`user:${id}`), { user: { id } }),
  listBranches: async () => (data.calls.push('branches'), { branches: [] }),
  branchDetail: async (id: string) => (data.calls.push(`branch:${id}`), { branch: { id } }),
  listRequests: async (o: unknown) => (data.calls.push(`requests:${JSON.stringify(o)}`), { requests: [] }),
}));

const me = await import('../../src/app/api/admin/me/route');
const dashboard = await import('../../src/app/api/admin/dashboard/route');
const users = await import('../../src/app/api/admin/users/route');
const user = await import('../../src/app/api/admin/users/[id]/route');
const branches = await import('../../src/app/api/admin/branches/route');
const branch = await import('../../src/app/api/admin/branches/[id]/route');
const requests = await import('../../src/app/api/admin/requests/route');

const ID = '0b6f1f3c-2f6e-4c49-9a64-4a3e7c1d2b10';
const req = (path: string, token = true) =>
  new Request(`http://localhost${path}`, { headers: token ? { Authorization: 'Bearer t' } : {} });
const ctx = (params: Record<string, string> = {}) => ({ params: Promise.resolve(params) }) as never;

const routes: [string, (token?: boolean) => Promise<Response>][] = [
  ['dashboard', (t = true) => dashboard.GET(req('/api/admin/dashboard', t), ctx())],
  ['users', (t = true) => users.GET(req('/api/admin/users?q=ada', t), ctx())],
  ['user', (t = true) => user.GET(req(`/api/admin/users/${ID}`, t), ctx({ id: ID }))],
  ['branches', (t = true) => branches.GET(req('/api/admin/branches', t), ctx())],
  ['branch', (t = true) => branch.GET(req(`/api/admin/branches/${ID}`, t), ctx({ id: ID }))],
  ['requests', (t = true) => requests.GET(req('/api/admin/requests', t), ctx())],
];

beforeEach(() => {
  process.env.KIVORA_ADMIN_EMAILS = 'Owner@Example.com, second@example.com';
  auth.user = { id: 'u1', email: 'owner@example.com', email_confirmed_at: '2026-01-01T00:00:00Z' };
  data.calls = [];
});
afterEach(() => {
  delete process.env.KIVORA_ADMIN_EMAILS;
});

describe('web admin access', () => {
  it('rejects requests without a session, and reads nothing', async () => {
    for (const [name, call] of routes) {
      expect((await call(false)).status, name).toBe(401);
    }
    expect((await me.GET(req('/api/admin/me', false))).status).toBe(401);
    expect(data.calls).toEqual([]);
  });

  it('rejects a signed-in user who is not on the admin list, and reads nothing', async () => {
    auth.user = { id: 'u2', email: 'member@example.com', email_confirmed_at: '2026-01-01T00:00:00Z' };
    for (const [name, call] of routes) {
      const res = await call();
      expect(res.status, name).toBe(403);
      expect((await res.json()).error).toMatch(/not a Kivora web administrator/);
    }
    expect((await me.GET(req('/api/admin/me'))).status).toBe(403);
    expect(data.calls).toEqual([]);
  });

  it('rejects a listed address whose email is not verified', async () => {
    auth.user = { id: 'u3', email: 'owner@example.com', email_confirmed_at: null };
    expect((await dashboard.GET(req('/api/admin/dashboard'), ctx())).status).toBe(403);
    expect(data.calls).toEqual([]);
  });

  it('refuses everyone when no administrators are configured', async () => {
    delete process.env.KIVORA_ADMIN_EMAILS;
    const res = await dashboard.GET(req('/api/admin/dashboard'), ctx());
    expect(res.status).toBe(503);
    expect(data.calls).toEqual([]);
  });

  it('lets a listed, verified admin in (case-insensitive) and never caches', async () => {
    auth.user = { id: 'u1', email: 'OWNER@example.com', email_confirmed_at: '2026-01-01T00:00:00Z' };
    for (const [name, call] of routes) {
      const res = await call();
      expect(res.status, name).toBe(200);
      expect(res.headers.get('cache-control')).toBe('no-store');
    }
    const meRes = await me.GET(req('/api/admin/me'));
    expect(meRes.status).toBe(200);
    expect(await meRes.json()).toMatchObject({ email: 'OWNER@example.com', admins: ['owner@example.com', 'second@example.com'] });
  });

  it('passes search and paging through, and rejects malformed ids', async () => {
    await users.GET(req('/api/admin/users?q=ada&page=3&pageSize=10'), ctx());
    expect(data.calls).toContain('users:{"q":"ada","page":3,"pageSize":10}');

    await requests.GET(req('/api/admin/requests?status=drop+table'), ctx());
    expect(data.calls).toContain('requests:{"status":"open","page":1,"pageSize":25}');

    const bad = await user.GET(req('/api/admin/users/not-a-uuid'), ctx({ id: 'not-a-uuid' }));
    expect(bad.status).toBe(404);
    expect(data.calls.some((c) => c.startsWith('user:'))).toBe(false);
  });
});
