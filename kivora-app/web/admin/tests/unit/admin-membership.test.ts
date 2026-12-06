import { describe, expect, it } from 'vitest';
import { deriveMembership, type AssignmentRow, type RequestRow } from '../../src/lib/admin/membership';
import { cleanSearch } from '../../src/lib/server/admin-data';

const a = (over: Partial<AssignmentRow>): AssignmentRow => ({
  id: 'a1',
  user_id: 'u',
  branch_id: 'b1',
  role: 'member',
  is_active: true,
  created_at: '2026-12-01T10:00:00Z',
  effective_from: '2026-12-01T10:00:00Z',
  effective_to: null,
  ...over,
});
const r = (over: Partial<RequestRow>): RequestRow => ({
  id: 'r1',
  user_id: 'u',
  branch_id: 'b1',
  status: 'pending',
  created_at: '2026-12-01T09:00:00Z',
  reviewed_at: null,
  ...over,
});

describe('membership state (account vs branch)', () => {
  it('a registered user with no requests has not joined a branch', () => {
    expect(deriveMembership([], [])).toMatchObject({ state: 'not_joined', branchId: null });
  });

  it('an open request means waiting for approval in that branch', () => {
    expect(deriveMembership([], [r({ status: 'pending', branch_id: 'b2' })])).toMatchObject({ state: 'pending', branchId: 'b2' });
    expect(deriveMembership([], [r({ status: 'needs_information' })]).state).toBe('pending');
  });

  it('an active assignment means member, whatever old requests say', () => {
    const m = deriveMembership([a({})], [r({ status: 'approved', reviewed_at: '2026-12-01T10:00:00Z' })]);
    expect(m).toMatchObject({ state: 'in_branch', branchId: 'b1', since: '2026-12-01T10:00:00Z' });
  });

  it('a branch admin role outranks a member role and lists other branches', () => {
    const m = deriveMembership(
      [a({ id: 'x', branch_id: 'b1', role: 'member' }), a({ id: 'y', branch_id: 'b2', role: 'branch_admin' })],
      [],
    );
    expect(m).toMatchObject({ state: 'branch_admin', branchId: 'b2', otherBranchIds: ['b1'] });
  });

  it('an ended assignment means no longer a member (left or removed)', () => {
    const m = deriveMembership(
      [a({ is_active: false, effective_to: '2026-12-03T00:00:00Z' })],
      [r({ status: 'approved', reviewed_at: '2026-12-01T10:00:00Z' })],
    );
    expect(m).toMatchObject({ state: 'removed', branchId: 'b1', since: '2026-12-03T00:00:00Z' });
  });

  it('a later rejection after leaving shows as not accepted', () => {
    const m = deriveMembership(
      [a({ is_active: false, effective_to: '2026-12-03T00:00:00Z' })],
      [r({ id: 'r2', status: 'rejected', branch_id: 'b3', created_at: '2026-12-04T00:00:00Z', reviewed_at: '2026-12-05T00:00:00Z' })],
    );
    expect(m).toMatchObject({ state: 'rejected', branchId: 'b3' });
  });

  it('a cancelled request alone leaves the user not joined', () => {
    expect(deriveMembership([], [r({ status: 'cancelled' })]).state).toBe('not_joined');
  });

  it('rejoining after leaving: a new pending request wins', () => {
    const m = deriveMembership(
      [a({ is_active: false, effective_to: '2026-12-03T00:00:00Z' })],
      [r({ id: 'r9', status: 'pending', created_at: '2026-12-04T00:00:00Z' })],
    );
    expect(m.state).toBe('pending');
  });
});

describe('search text', () => {
  it('removes characters that could change the database filter', () => {
    expect(cleanSearch('ada),role.eq.admin')).toBe('ada role.eq.admin');
    expect(cleanSearch('100%*')).toBe('100');
    expect(cleanSearch('  "x"  ')).toBe('x');
    expect(cleanSearch(null)).toBe('');
  });

  it('caps very long input', () => {
    expect(cleanSearch('a'.repeat(500))).toHaveLength(80);
  });
});
