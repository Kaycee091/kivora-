import { describe, expect, it } from 'vitest';
import { branchDetail, listBranches, listRequests, listUsers, loadDashboard } from '../../src/lib/server/admin-data';

// A small in-memory stand-in for the Supabase query builder: it applies the
// same filters, ordering and ranges the admin queries use, over fixed rows.
type Row = Record<string, unknown>;
type Tables = Record<string, Row[]>;

function fakeDb(tables: Tables) {
  const calls: string[] = [];
  const from = (table: string) => {
    let rows = [...(tables[table] ?? [])];
    let head = false;
    let wantCount = false;
    let single = false;
    const b = {
      select(_cols: string, opts?: { count?: string; head?: boolean }) {
        wantCount = !!opts?.count;
        head = !!opts?.head;
        return b;
      },
      eq: (c: string, v: unknown) => ((rows = rows.filter((r) => r[c] === v)), b),
      in: (c: string, vs: unknown[]) => ((rows = rows.filter((r) => vs.includes(r[c]))), b),
      gte: (c: string, v: string) => ((rows = rows.filter((r) => typeof r[c] === 'string' && (r[c] as string) >= v)), b),
      like: (c: string, p: string) => ((rows = rows.filter((r) => String(r[c]).startsWith(p.replace(/%$/, '')))), b),
      not: (c: string, _op: string, _v: null) => ((rows = rows.filter((r) => r[c] != null)), b),
      or(expr: string) {
        const terms = expr.split(/,(?![^(]*\))/);
        rows = rows.filter((r) =>
          terms.some((t) => {
            const m = /^(\w+)\.(ilike|in)\.(.*)$/.exec(t)!;
            if (m[2] === 'in') return m[3].slice(1, -1).split(',').includes(String(r[m[1]]));
            return String(r[m[1]] ?? '').toLowerCase().includes(m[3].replace(/%/g, '').toLowerCase());
          }),
        );
        return b;
      },
      order(c: string, o?: { ascending?: boolean }) {
        const asc = o?.ascending ?? true;
        rows.sort((x, y) => {
          const a = x[c] as string | null, z = y[c] as string | null;
          if (a == null) return 1;
          if (z == null) return -1;
          return asc ? a.localeCompare(z) : z.localeCompare(a);
        });
        return b;
      },
      limit: (n: number) => ((rows = rows.slice(0, n)), b),
      range: (f: number, t: number) => (((b as { _total?: number })._total = rows.length), (rows = rows.slice(f, t + 1)), b),
      maybeSingle: () => ((single = true), b),
      then(resolve: (v: unknown) => void) {
        calls.push(table);
        const total = (b as { _total?: number })._total ?? rows.length;
        if (single) return resolve({ data: rows[0] ?? null, error: null });
        resolve({ data: head ? null : rows, error: null, count: wantCount ? total : null });
      },
    };
    return b;
  };
  return {
    calls,
    db: {
      from,
      auth: { admin: { getUserById: async () => ({ data: { user: null } }) } },
    } as never,
  };
}

const now = Date.now();
const ago = (h: number) => new Date(now - h * 3600_000).toISOString();

const fixture = (): Tables => ({
  profiles: [
    { id: 'u1', full_name: 'Ada Admin', email: 'ada@x.org', account_status: 'active', created_at: ago(24 * 30) },
    { id: 'u2', full_name: 'Ben Member', email: 'ben@x.org', account_status: 'active', created_at: ago(24 * 10) },
    { id: 'u3', full_name: 'Cara Waiting', email: 'cara@x.org', account_status: 'active', created_at: ago(30) },
    { id: 'u4', full_name: 'Dan New', email: 'dan@x.org', account_status: 'active', created_at: ago(2) },
    { id: 'u5', full_name: 'Eve Left', email: 'eve@x.org', account_status: 'deactivated', created_at: ago(24 * 20) },
  ],
  member_ids: [
    { user_id: 'u1', member_id: '111111' },
    { user_id: 'u2', member_id: '222222' },
    { user_id: 'u3', member_id: '333333' },
    { user_id: 'u4', member_id: '444444' },
    { user_id: 'u5', member_id: '555555' },
  ],
  branches: [
    { id: 'b1', name: 'Techverve', branch_code: 'TV-1', created_at: ago(24 * 30), created_by: 'u1', organization_id: null },
  ],
  user_branch_assignments: [
    { id: 'a1', user_id: 'u1', branch_id: 'b1', role: 'branch_admin', is_active: true, created_at: ago(24 * 30), effective_from: ago(24 * 30), effective_to: null },
    { id: 'a2', user_id: 'u2', branch_id: 'b1', role: 'member', is_active: true, created_at: ago(24 * 5), effective_from: ago(24 * 5), effective_to: null },
    { id: 'a5', user_id: 'u5', branch_id: 'b1', role: 'member', is_active: false, created_at: ago(24 * 15), effective_from: ago(24 * 15), effective_to: ago(5) },
  ],
  branch_membership_requests: [
    { id: 'r2', user_id: 'u2', branch_id: 'b1', status: 'approved', created_at: ago(24 * 6), reviewed_at: ago(24 * 5), decision_reason: null },
    { id: 'r3', user_id: 'u3', branch_id: 'b1', status: 'pending', created_at: ago(20), reviewed_at: null, decision_reason: null },
    { id: 'r5', user_id: 'u5', branch_id: 'b1', status: 'approved', created_at: ago(24 * 16), reviewed_at: ago(24 * 15), decision_reason: null },
  ],
  branch_invite_codes: [
    { branch_id: 'b1', code: 'KAYCEE2006', expires_at: ago(-24 * 30), is_revoked: false, used_count: 3, max_uses: 50, created_at: ago(24 * 30) },
    { branch_id: 'b1', code: 'OLDCODE', expires_at: ago(24), is_revoked: false, used_count: 1, max_uses: 50, created_at: ago(24 * 60) },
  ],
  organizations: [],
});

describe('dashboard data', () => {
  it('counts users, new users, branch members and waiting requests from the data', async () => {
    const { db } = fakeDb(fixture());
    const d = await loadDashboard(db);
    expect(d.totals).toMatchObject({
      totalUsers: 5,
      newThisWeek: 2, // u3 and u4
      inBranch: 2, // u1 (admin) and u2
      notInBranch: 3,
      pendingRequests: 1,
      approvedThisWeek: 1, // r2
    });
  });

  it('lists the newest registrations first, with account and branch shown separately', async () => {
    const { db } = fakeDb(fixture());
    const d = await loadDashboard(db);
    expect(d.latestUsers.map((u) => u.name)).toEqual(['Dan New', 'Cara Waiting', 'Ben Member', 'Eve Left', 'Ada Admin']);
    const byName = Object.fromEntries(d.latestUsers.map((u) => [u.name, u]));
    expect(byName['Dan New'].membership).toMatchObject({ state: 'not_joined', branchName: null });
    expect(byName['Dan New'].memberId).toBe('444444');
    expect(byName['Cara Waiting'].membership).toMatchObject({ state: 'pending', branchName: 'Techverve' });
    expect(byName['Ben Member'].membership).toMatchObject({ state: 'in_branch', branchName: 'Techverve' });
    expect(byName['Ada Admin'].membership.state).toBe('branch_admin');
    expect(byName['Eve Left'].membership.state).toBe('removed');
    expect(byName['Eve Left'].accountStatus).toBe('deactivated');
  });

  it('builds one activity feed, newest first, with no duplicate entries', async () => {
    const { db } = fakeDb(fixture());
    const d = await loadDashboard(db);
    const keys = d.activity.map((a) => a.key);
    expect(new Set(keys).size).toBe(keys.length);
    const times = d.activity.map((a) => Date.parse(a.at));
    expect([...times].sort((a, b) => b - a)).toEqual(times);
    expect(d.activity[0]).toMatchObject({ kind: 'registered', userName: 'Dan New' });
    expect(d.activity.find((a) => a.kind === 'left')).toMatchObject({ userName: 'Eve Left', branchName: 'Techverve' });
    expect(d.activity.find((a) => a.kind === 'requested' && a.userId === 'u3')).toBeTruthy();

    // Loading again gives the same entries, not extra copies.
    const again = await loadDashboard(db);
    expect(again.activity.map((a) => a.key)).toEqual(keys);
  });
});

describe('users list', () => {
  it('finds users by name, email or member ID, newest first', async () => {
    const { db } = fakeDb(fixture());
    expect((await listUsers({ q: 'cara' }, db)).users.map((u) => u.id)).toEqual(['u3']);
    expect((await listUsers({ q: 'BEN@X' }, db)).users.map((u) => u.id)).toEqual(['u2']);
    expect((await listUsers({ q: '555555' }, db)).users.map((u) => u.id)).toEqual(['u5']);
    const all = await listUsers({}, db);
    expect(all.total).toBe(5);
    expect(all.users[0].id).toBe('u4');
  });

  it('pages through results', async () => {
    const { db } = fakeDb(fixture());
    const p2 = await listUsers({ page: 2, pageSize: 2 }, db);
    expect(p2.users.map((u) => u.id)).toEqual(['u2', 'u5']);
    expect(p2.total).toBe(5);
  });
});

describe('branches and requests', () => {
  it('counts members, admins and waiting requests per branch; shows only usable invite codes', async () => {
    const { db } = fakeDb(fixture());
    const { branches } = await listBranches(db);
    expect(branches[0]).toMatchObject({ name: 'Techverve', branchCode: 'TV-1', members: 1, admins: 1, pendingRequests: 1, approvedThisWeek: 1, inviteCodes: ['KAYCEE2006'] });
  });

  it('branch page lists members, waiting, recently approved and recently left', async () => {
    const { db } = fakeDb(fixture());
    const d = await branchDetail('b1', db);
    expect(d.members.map((m) => m.name).sort()).toEqual(['Ada Admin', 'Ben Member']);
    expect(d.pending.map((p) => p.name)).toEqual(['Cara Waiting']);
    expect(d.recentlyApproved.map((p) => p.name)).toEqual(['Ben Member', 'Eve Left']);
    expect(d.recentlyLeft.map((p) => p.name)).toEqual(['Eve Left']);
    expect(d.inviteCodes.find((c) => c.code === 'OLDCODE')?.live).toBe(false);
  });

  it('requests: waiting by default, other statuses on request', async () => {
    const { db } = fakeDb(fixture());
    const open = await listRequests({}, db);
    expect(open.requests.map((r) => [r.name, r.branchName, r.status])).toEqual([['Cara Waiting', 'Techverve', 'pending']]);
    const approved = await listRequests({ status: 'approved' }, db);
    expect(approved.requests.map((r) => r.name)).toEqual(['Ben Member', 'Eve Left']);
  });
});
