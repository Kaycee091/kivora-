// Read-only queries for the web admin. Called only after requireAdmin(), and
// run with the server's service-role client, so they never reach the browser.
// Only the fields the pages show are returned: no phone numbers, ID numbers,
// PINs, tokens or passwords.
import type { SupabaseClient } from '@supabase/supabase-js';
import {
  deriveMembership,
  type AssignmentRow,
  type Membership,
  type RequestRow,
} from '@/lib/admin/membership';
import { ApiError } from './http';
import { getAdmin } from './supabase';

const DAY = 24 * 60 * 60 * 1000;
const PAGE = 1000; // PostgREST's default row limit
const CHUNK = 150; // ids per `in (...)` filter, to keep URLs short

type Db = SupabaseClient;

function fail(what: string, error: { message: string; code?: string }): never {
  console.error(`[admin] ${what}:`, error);
  throw new ApiError(500, `Could not load ${what}. Please try again.`);
}

/** Runs a query page by page so results are not cut at 1000 rows. */
async function selectAll<T>(what: string, page: (from: number, to: number) => PromiseLike<{ data: T[] | null; error: { message: string } | null }>, cap = 50_000): Promise<T[]> {
  const out: T[] = [];
  for (let from = 0; from < cap; from += PAGE) {
    const { data, error } = await page(from, from + PAGE - 1);
    if (error) fail(what, error);
    out.push(...(data ?? []));
    if (!data || data.length < PAGE) break;
  }
  return out;
}

async function inChunks<T>(ids: string[], what: string, run: (chunk: string[]) => PromiseLike<{ data: T[] | null; error: { message: string } | null }>): Promise<T[]> {
  const unique = [...new Set(ids.filter(Boolean))];
  const out: T[] = [];
  for (let i = 0; i < unique.length; i += CHUNK) {
    const { data, error } = await run(unique.slice(i, i + CHUNK));
    if (error) fail(what, error);
    out.push(...(data ?? []));
  }
  return out;
}

async function count(what: string, q: PromiseLike<{ count: number | null; error: { message: string } | null }>): Promise<number> {
  const { count: n, error } = await q;
  if (error) fail(what, error);
  return n ?? 0;
}

// ---------------------------------------------------------------- lookups

export interface PersonSummary {
  id: string;
  name: string;
  email: string;
  memberId: string | null;
  accountStatus: string;
  registeredAt: string;
}

export interface MembershipView extends Membership {
  branchName: string | null;
}

const PROFILE_FIELDS = 'id, full_name, email, account_status, created_at';
interface ProfileRow { id: string; full_name: string; email: string; account_status: string; created_at: string }

async function branchNames(db: Db, ids: string[]): Promise<Map<string, string>> {
  const rows = await inChunks<{ id: string; name: string }>(ids, 'branches', (c) => db.from('branches').select('id, name').in('id', c));
  return new Map(rows.map((r) => [r.id, r.name]));
}

async function memberIds(db: Db, userIds: string[]): Promise<Map<string, string>> {
  const rows = await inChunks<{ user_id: string; member_id: string }>(userIds, 'member IDs', (c) =>
    db.from('member_ids').select('user_id, member_id').in('user_id', c));
  return new Map(rows.map((r) => [r.user_id, r.member_id]));
}

async function profilesById(db: Db, ids: string[]): Promise<Map<string, ProfileRow>> {
  const rows = await inChunks<ProfileRow>(ids, 'users', (c) => db.from('profiles').select(PROFILE_FIELDS).in('id', c));
  return new Map(rows.map((r) => [r.id, r]));
}

const ASSIGNMENT_FIELDS = 'id, user_id, branch_id, role, is_active, created_at, effective_from, effective_to';
const REQUEST_FIELDS = 'id, user_id, branch_id, status, created_at, reviewed_at, decision_reason';

/** Membership for each of these people, with branch names filled in. */
async function membershipFor(db: Db, userIds: string[]): Promise<Map<string, MembershipView>> {
  const [assignments, requests] = await Promise.all([
    inChunks<AssignmentRow>(userIds, 'memberships', (c) => db.from('user_branch_assignments').select(ASSIGNMENT_FIELDS).in('user_id', c)),
    inChunks<RequestRow>(userIds, 'membership requests', (c) => db.from('branch_membership_requests').select(REQUEST_FIELDS).in('user_id', c)),
  ]);
  const derived = new Map<string, Membership>();
  for (const id of userIds) {
    derived.set(id, deriveMembership(assignments.filter((a) => a.user_id === id), requests.filter((r) => r.user_id === id)));
  }
  const names = await branchNames(db, [...derived.values()].map((m) => m.branchId ?? ''));
  return new Map([...derived].map(([id, m]) => [id, { ...m, branchName: m.branchId ? names.get(m.branchId) ?? null : null }]));
}

async function summarize(db: Db, profiles: ProfileRow[]): Promise<(PersonSummary & { membership: MembershipView })[]> {
  const ids = profiles.map((p) => p.id);
  const [mids, memberships] = await Promise.all([memberIds(db, ids), membershipFor(db, ids)]);
  return profiles.map((p) => ({
    id: p.id,
    name: p.full_name,
    email: p.email,
    memberId: mids.get(p.id) ?? null,
    accountStatus: p.account_status,
    registeredAt: p.created_at,
    membership: memberships.get(p.id)!,
  }));
}

// -------------------------------------------------------------- dashboard

export type ActivityKind = 'registered' | 'requested' | 'approved' | 'rejected' | 'left' | 'branch_created';

export interface ActivityItem {
  key: string; // stable and unique, so repeated loads never duplicate an entry
  kind: ActivityKind;
  at: string;
  userId: string | null;
  userName: string | null;
  branchId: string | null;
  branchName: string | null;
}

export async function loadDashboard(db: Db = getAdmin()) {
  const now = Date.now();
  const weekAgo = new Date(now - 7 * DAY).toISOString();
  const dayStart = new Date(new Date().setUTCHours(0, 0, 0, 0)).toISOString();

  const [totalUsers, newThisWeek, newToday, pendingRequests, approvedThisWeek, activeAssignments, latestProfiles] = await Promise.all([
    count('user count', db.from('profiles').select('id', { count: 'exact', head: true })),
    count('new users', db.from('profiles').select('id', { count: 'exact', head: true }).gte('created_at', weekAgo)),
    count('new users', db.from('profiles').select('id', { count: 'exact', head: true }).gte('created_at', dayStart)),
    count('pending requests', db.from('branch_membership_requests').select('id', { count: 'exact', head: true }).in('status', ['pending', 'needs_information'])),
    count('approvals', db.from('branch_membership_requests').select('id', { count: 'exact', head: true }).eq('status', 'approved').gte('reviewed_at', weekAgo)),
    selectAll<{ user_id: string }>('memberships', (f, t) => db.from('user_branch_assignments').select('user_id').eq('is_active', true).range(f, t)),
    db.from('profiles').select(PROFILE_FIELDS).order('created_at', { ascending: false }).limit(10),
  ]);
  if (latestProfiles.error) fail('latest users', latestProfiles.error);

  const inBranch = new Set(activeAssignments.map((a) => a.user_id)).size;
  const [latestUsers, activity] = await Promise.all([
    summarize(db, latestProfiles.data ?? []),
    loadActivity(db, 15),
  ]);

  return {
    totals: {
      totalUsers,
      newThisWeek,
      newToday,
      inBranch,
      notInBranch: Math.max(0, totalUsers - inBranch),
      pendingRequests,
      approvedThisWeek,
    },
    latestUsers,
    activity,
    generatedAt: new Date(now).toISOString(),
  };
}

/** The newest registrations, requests, decisions, departures and new branches. */
export async function loadActivity(db: Db, limit: number): Promise<ActivityItem[]> {
  const [profiles, sent, decided, ended, branches] = await Promise.all([
    db.from('profiles').select('id, full_name, created_at').order('created_at', { ascending: false }).limit(limit),
    db.from('branch_membership_requests').select('id, user_id, branch_id, created_at').order('created_at', { ascending: false }).limit(limit),
    db.from('branch_membership_requests').select('id, user_id, branch_id, status, reviewed_at').in('status', ['approved', 'rejected']).not('reviewed_at', 'is', null).order('reviewed_at', { ascending: false }).limit(limit),
    db.from('user_branch_assignments').select('id, user_id, branch_id, effective_to').eq('is_active', false).eq('role', 'member').not('effective_to', 'is', null).order('effective_to', { ascending: false }).limit(limit),
    db.from('branches').select('id, name, created_by, created_at').order('created_at', { ascending: false }).limit(limit),
  ]);
  for (const [what, r] of [['new users', profiles], ['requests', sent], ['decisions', decided], ['departures', ended], ['branches', branches]] as const) {
    if (r.error) fail(what, r.error);
  }

  const items: Omit<ActivityItem, 'userName' | 'branchName'>[] = [];
  for (const p of profiles.data ?? []) items.push({ key: `registered:${p.id}`, kind: 'registered', at: p.created_at, userId: p.id, branchId: null });
  for (const r of sent.data ?? []) items.push({ key: `requested:${r.id}`, kind: 'requested', at: r.created_at, userId: r.user_id, branchId: r.branch_id });
  for (const r of decided.data ?? []) items.push({ key: `${r.status}:${r.id}`, kind: r.status as ActivityKind, at: r.reviewed_at!, userId: r.user_id, branchId: r.branch_id });
  for (const a of ended.data ?? []) items.push({ key: `left:${a.id}:${a.effective_to}`, kind: 'left', at: a.effective_to!, userId: a.user_id, branchId: a.branch_id });
  for (const b of branches.data ?? []) items.push({ key: `branch:${b.id}`, kind: 'branch_created', at: b.created_at, userId: b.created_by, branchId: b.id });

  const unique = [...new Map(items.map((i) => [i.key, i])).values()]
    .sort((a, b) => Date.parse(b.at) - Date.parse(a.at))
    .slice(0, limit);
  const [people, names] = await Promise.all([
    profilesById(db, unique.map((i) => i.userId ?? '')),
    branchNames(db, unique.map((i) => i.branchId ?? '')),
  ]);
  return unique.map((i) => ({
    ...i,
    userName: i.userId ? people.get(i.userId)?.full_name ?? null : null,
    branchName: i.branchId ? names.get(i.branchId) ?? null : null,
  }));
}

// ------------------------------------------------------------------ users

/** Keeps a search safe to place inside a PostgREST `or(...)` filter. */
export function cleanSearch(raw: string | null | undefined): string {
  return (raw ?? '').replace(/[,()*%\\:"']/g, ' ').replace(/\s+/g, ' ').trim().slice(0, 80);
}

export async function listUsers(opts: { q?: string; page?: number; pageSize?: number }, db: Db = getAdmin()) {
  const pageSize = Math.min(Math.max(opts.pageSize ?? 25, 1), 100);
  const page = Math.max(opts.page ?? 1, 1);
  const q = cleanSearch(opts.q);

  let query = db.from('profiles').select(PROFILE_FIELDS, { count: 'exact' });
  if (q) {
    const terms = [`full_name.ilike.%${q}%`, `email.ilike.%${q}%`];
    if (/^\d{3,6}$/.test(q)) {
      // Member IDs are six digits; match the whole ID or its start.
      const { data, error } = await db.from('member_ids').select('user_id').like('member_id', `${q}%`).limit(100);
      if (error) fail('member IDs', error);
      if (data && data.length) terms.push(`id.in.(${data.map((d) => d.user_id).join(',')})`);
    }
    query = query.or(terms.join(','));
  }
  const from = (page - 1) * pageSize;
  const { data, error, count: total } = await query.order('created_at', { ascending: false }).range(from, from + pageSize - 1);
  if (error) fail('users', error);

  return { users: await summarize(db, data ?? []), total: total ?? 0, page, pageSize, q };
}

export async function userDetail(id: string, db: Db = getAdmin()) {
  const { data: profile, error } = await db.from('profiles').select('*').eq('id', id).maybeSingle();
  if (error) fail('this user', error);
  if (!profile) throw new ApiError(404, 'User not found.');

  const [mids, assignments, requests, auth] = await Promise.all([
    memberIds(db, [id]),
    db.from('user_branch_assignments').select(ASSIGNMENT_FIELDS).eq('user_id', id).order('created_at', { ascending: false }),
    db.from('branch_membership_requests').select(REQUEST_FIELDS).eq('user_id', id).order('created_at', { ascending: false }),
    db.auth.admin.getUserById(id),
  ]);
  if (assignments.error) fail('memberships', assignments.error);
  if (requests.error) fail('membership requests', requests.error);

  const a = (assignments.data ?? []) as AssignmentRow[];
  const r = (requests.data ?? []) as RequestRow[];
  const names = await branchNames(db, [...a.map((x) => x.branch_id), ...r.map((x) => x.branch_id)]);
  const membership = deriveMembership(a, r);
  const authUser = auth.data?.user;

  return {
    user: {
      id,
      name: profile.full_name as string,
      email: profile.email as string,
      memberId: mids.get(id) ?? null,
      accountStatus: profile.account_status as string,
      registeredAt: profile.created_at as string,
      deactivatedAt: (profile.deactivated_at as string | undefined) ?? null,
      emailVerified: authUser ? !!authUser.email_confirmed_at : null,
      lastSignInAt: authUser?.last_sign_in_at ?? null,
    },
    membership: { ...membership, branchName: membership.branchId ? names.get(membership.branchId) ?? null : null },
    branches: a.map((x) => ({
      id: x.id,
      branchId: x.branch_id,
      branchName: names.get(x.branch_id) ?? 'Unknown branch',
      role: x.role,
      active: x.is_active,
      from: x.effective_from ?? x.created_at,
      to: x.effective_to ?? null,
    })),
    requests: r.map((x) => ({
      id: x.id,
      branchId: x.branch_id,
      branchName: names.get(x.branch_id) ?? 'Unknown branch',
      status: x.status,
      sentAt: x.created_at,
      decidedAt: x.reviewed_at ?? null,
      reason: x.decision_reason ?? null,
    })),
  };
}

// --------------------------------------------------------------- branches

interface InviteRow { branch_id: string; code: string; expires_at: string; is_revoked: boolean; used_count: number; max_uses: number }

const liveInvite = (i: InviteRow, now: number) => !i.is_revoked && Date.parse(i.expires_at) > now && i.used_count < i.max_uses;

export async function listBranches(db: Db = getAdmin()) {
  const now = Date.now();
  const weekAgo = new Date(now - 7 * DAY).toISOString();
  const [branches, assignments, pending, approved, invites] = await Promise.all([
    selectAll<{ id: string; name: string; branch_code: string | null; created_at: string }>('branches', (f, t) =>
      db.from('branches').select('id, name, branch_code, created_at').order('name').range(f, t)),
    selectAll<{ branch_id: string; role: string }>('memberships', (f, t) =>
      db.from('user_branch_assignments').select('branch_id, role').eq('is_active', true).range(f, t)),
    selectAll<{ branch_id: string }>('pending requests', (f, t) =>
      db.from('branch_membership_requests').select('branch_id').in('status', ['pending', 'needs_information']).range(f, t)),
    selectAll<{ branch_id: string; reviewed_at: string }>('approvals', (f, t) =>
      db.from('branch_membership_requests').select('branch_id, reviewed_at').eq('status', 'approved').gte('reviewed_at', weekAgo).range(f, t)),
    selectAll<InviteRow>('invite codes', (f, t) =>
      db.from('branch_invite_codes').select('branch_id, code, expires_at, is_revoked, used_count, max_uses').range(f, t)),
  ]);

  const tally = <T extends { branch_id: string }>(rows: T[], keep: (r: T) => boolean = () => true) => {
    const m = new Map<string, number>();
    for (const r of rows) if (keep(r)) m.set(r.branch_id, (m.get(r.branch_id) ?? 0) + 1);
    return m;
  };
  const members = tally(assignments, (a) => a.role === 'member');
  const admins = tally(assignments, (a) => a.role !== 'member');
  const pend = tally(pending);
  const appr = tally(approved);

  return {
    branches: branches.map((b) => ({
      id: b.id,
      name: b.name,
      branchCode: b.branch_code,
      inviteCodes: invites.filter((i) => i.branch_id === b.id && liveInvite(i, now)).map((i) => i.code),
      members: members.get(b.id) ?? 0,
      admins: admins.get(b.id) ?? 0,
      pendingRequests: pend.get(b.id) ?? 0,
      approvedThisWeek: appr.get(b.id) ?? 0,
      createdAt: b.created_at,
    })),
  };
}

export async function branchDetail(id: string, db: Db = getAdmin()) {
  const now = Date.now();
  const { data: branch, error } = await db.from('branches').select('id, name, branch_code, created_at, organization_id').eq('id', id).maybeSingle();
  if (error) fail('this branch', error);
  if (!branch) throw new ApiError(404, 'Branch not found.');

  const [active, pending, approved, ended, invites, org] = await Promise.all([
    selectAll<AssignmentRow>('members', (f, t) =>
      db.from('user_branch_assignments').select(ASSIGNMENT_FIELDS).eq('branch_id', id).eq('is_active', true).order('created_at', { ascending: false }).range(f, t)),
    db.from('branch_membership_requests').select(REQUEST_FIELDS).eq('branch_id', id).in('status', ['pending', 'needs_information']).order('created_at', { ascending: false }).limit(200),
    db.from('branch_membership_requests').select(REQUEST_FIELDS).eq('branch_id', id).eq('status', 'approved').order('reviewed_at', { ascending: false }).limit(10),
    db.from('user_branch_assignments').select(ASSIGNMENT_FIELDS).eq('branch_id', id).eq('is_active', false).not('effective_to', 'is', null).order('effective_to', { ascending: false }).limit(10),
    db.from('branch_invite_codes').select('branch_id, code, expires_at, is_revoked, used_count, max_uses').eq('branch_id', id).order('created_at', { ascending: false }),
    branch.organization_id
      ? db.from('organizations').select('name').eq('id', branch.organization_id).maybeSingle()
      : Promise.resolve({ data: null, error: null }),
  ]);
  for (const [what, r] of [['requests', pending], ['approvals', approved], ['departures', ended], ['invite codes', invites]] as const) {
    if (r.error) fail(what, r.error);
  }

  const pendingRows = (pending.data ?? []) as RequestRow[];
  const approvedRows = (approved.data ?? []) as RequestRow[];
  const endedRows = (ended.data ?? []) as AssignmentRow[];
  const people = [...active.map((a) => a.user_id), ...pendingRows.map((r) => r.user_id), ...approvedRows.map((r) => r.user_id), ...endedRows.map((a) => a.user_id)];
  const [profiles, mids] = await Promise.all([profilesById(db, people), memberIds(db, people)]);
  const person = (uid: string) => {
    const p = profiles.get(uid);
    return { userId: uid, name: p?.full_name ?? 'Unknown user', email: p?.email ?? '', memberId: mids.get(uid) ?? null };
  };

  return {
    branch: {
      id: branch.id as string,
      name: branch.name as string,
      branchCode: (branch.branch_code as string | null) ?? null,
      organization: (org.data as { name?: string } | null)?.name ?? null,
      createdAt: branch.created_at as string,
    },
    members: active.map((a) => ({ ...person(a.user_id), role: a.role, since: a.effective_from ?? a.created_at })),
    pending: pendingRows.map((r) => ({ ...person(r.user_id), requestId: r.id, status: r.status, sentAt: r.created_at })),
    recentlyApproved: approvedRows.map((r) => ({ ...person(r.user_id), requestId: r.id, approvedAt: r.reviewed_at ?? r.created_at })),
    recentlyLeft: endedRows.map((a) => ({ ...person(a.user_id), role: a.role, leftAt: a.effective_to! })),
    inviteCodes: ((invites.data ?? []) as InviteRow[]).map((i) => ({
      code: i.code,
      usedCount: i.used_count,
      maxUses: i.max_uses,
      expiresAt: i.expires_at,
      live: liveInvite(i, now),
      revoked: i.is_revoked,
    })),
  };
}

// --------------------------------------------------------------- requests

export const REQUEST_FILTERS = ['open', 'approved', 'rejected', 'cancelled', 'all'] as const;
export type RequestFilter = (typeof REQUEST_FILTERS)[number];

export async function listRequests(opts: { status?: RequestFilter; page?: number; pageSize?: number }, db: Db = getAdmin()) {
  const pageSize = Math.min(Math.max(opts.pageSize ?? 25, 1), 100);
  const page = Math.max(opts.page ?? 1, 1);
  const status = opts.status ?? 'open';

  let query = db.from('branch_membership_requests').select(REQUEST_FIELDS, { count: 'exact' });
  if (status === 'open') query = query.in('status', ['pending', 'needs_information']);
  else if (status !== 'all') query = query.eq('status', status);
  const from = (page - 1) * pageSize;
  const { data, error, count: total } = await query
    .order(status === 'open' || status === 'all' ? 'created_at' : 'reviewed_at', { ascending: false, nullsFirst: false })
    .range(from, from + pageSize - 1);
  if (error) fail('membership requests', error);

  const rows = (data ?? []) as RequestRow[];
  const [profiles, mids, names] = await Promise.all([
    profilesById(db, rows.map((r) => r.user_id)),
    memberIds(db, rows.map((r) => r.user_id)),
    branchNames(db, rows.map((r) => r.branch_id)),
  ]);
  return {
    requests: rows.map((r) => ({
      id: r.id,
      userId: r.user_id,
      name: profiles.get(r.user_id)?.full_name ?? 'Unknown user',
      email: profiles.get(r.user_id)?.email ?? '',
      memberId: mids.get(r.user_id) ?? null,
      branchId: r.branch_id,
      branchName: names.get(r.branch_id) ?? 'Unknown branch',
      status: r.status,
      sentAt: r.created_at,
      decidedAt: r.reviewed_at ?? null,
      reason: r.decision_reason ?? null,
    })),
    total: total ?? 0,
    page,
    pageSize,
    status,
  };
}
