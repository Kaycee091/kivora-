import { beforeEach, describe, expect, it, vi } from 'vitest';

// Stand-ins for Supabase: who the token belongs to, the password check, the
// database function and the admin calls that block sign-in.
const state = vi.hoisted(() => ({
  passwordOk: true,
  rpcError: null as null | { code: string; message: string },
  rpc: vi.fn(),
  ban: vi.fn(),
  signOut: vi.fn(),
  signInEmail: '' as string,
}));

vi.mock('@supabase/supabase-js', () => ({
  createClient: () => ({
    auth: {
      signInWithPassword: async ({ email }: { email: string }) => {
        state.signInEmail = email;
        return state.passwordOk
          ? { data: { user: { id: 'me' }, session: { access_token: 'new-token' } }, error: null }
          : { data: { user: null, session: null }, error: { message: 'Invalid login credentials' } };
      },
    },
  }),
}));

vi.mock('../../src/lib/server/supabase', async (orig) => {
  const real = await orig<typeof import('../../src/lib/server/supabase')>();
  return {
    ...real,
    requireUser: async (request: Request) => {
      if (!request.headers.get('authorization')) throw new (await import('../../src/lib/server/http')).ApiError(401, 'Sign in required.');
      return {
        user: { id: 'me', email: 'me@example.com' },
        client: {
          rpc: async (name: string) => {
            state.rpc(name);
            return { error: state.rpcError };
          },
        },
      };
    },
    getAdmin: () => ({
      auth: {
        admin: {
          updateUserById: async (id: string, attrs: unknown) => {
            state.ban(id, attrs);
            return { error: null };
          },
          signOut: async (token: string, scope: string) => {
            state.signOut(token, scope);
            return { error: null };
          },
        },
      },
    }),
  };
});

const { POST } = await import('../../src/app/api/account/deactivate/route');

const call = (body: unknown, auth = true) =>
  POST(
    new Request('http://localhost/api/account/deactivate', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', ...(auth ? { Authorization: 'Bearer my-token' } : {}) },
      body: JSON.stringify(body),
    }),
  );

describe('POST /api/account/deactivate', () => {
  beforeEach(() => {
    process.env.NEXT_PUBLIC_SUPABASE_URL = 'http://supabase.test';
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY = 'anon';
    state.passwordOk = true;
    state.rpcError = null;
    state.rpc.mockClear();
    state.ban.mockClear();
    state.signOut.mockClear();
  });

  it('needs a signed-in person', async () => {
    expect((await call({ password: 'x' }, false)).status).toBe(401);
    expect(state.ban).not.toHaveBeenCalled();
  });

  it('needs the password', async () => {
    expect((await call({})).status).toBe(400);
    expect(state.rpc).not.toHaveBeenCalled();
  });

  it('a wrong password changes nothing', async () => {
    state.passwordOk = false;
    const res = await call({ password: 'wrong' });
    expect(res.status).toBe(403);
    expect(state.rpc).not.toHaveBeenCalled();
    expect(state.ban).not.toHaveBeenCalled();
  });

  it('only ever deactivates the caller, whatever the body says', async () => {
    const res = await call({ password: 'right', userId: 'someone-else', email: 'victim@example.com' });
    expect(res.status).toBe(200);
    expect(state.signInEmail).toBe('me@example.com');
    expect(state.rpc).toHaveBeenCalledWith('deactivate_my_account');
    expect(state.ban).toHaveBeenCalledTimes(1);
    expect(state.ban.mock.calls[0][0]).toBe('me');
    expect(state.signOut).toHaveBeenCalledWith('my-token', 'global');
  });

  it('stops before blocking sign-in when the database refuses (e.g. the only admin)', async () => {
    state.rpcError = { code: '22023', message: 'You are the only admin of North. Add another admin before deactivating your account.' };
    const res = await call({ password: 'right' });
    expect(res.status).toBe(400);
    expect(((await res.json()) as { error: string }).error).toContain('only admin');
    expect(state.ban).not.toHaveBeenCalled();
  });

  it('explains when the database update is missing', async () => {
    state.rpcError = { code: 'PGRST202', message: 'Could not find the function' };
    const res = await call({ password: 'right' });
    expect(res.status).toBe(503);
    expect(((await res.json()) as { error: string }).error).toContain('00020');
    expect(state.ban).not.toHaveBeenCalled();
  });
});
