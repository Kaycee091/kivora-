'use client';

import { useQuery, keepPreviousData } from '@tanstack/react-query';
import { supabase } from '@/lib/supabase/client';
import type { MembershipState } from './membership';

export class AdminApiError extends Error {
  constructor(public status: number, message: string) {
    super(message);
  }
}

/** GET an /api/admin route with the signed-in session. */
export async function adminFetch<T>(path: string): Promise<T> {
  const { data } = await supabase.auth.getSession(); // refreshes an expired token
  const token = data.session?.access_token;
  if (!token) throw new AdminApiError(401, 'Please sign in.');
  let res: Response;
  try {
    res = await fetch(path, { headers: { Authorization: `Bearer ${token}` }, cache: 'no-store' });
  } catch {
    throw new AdminApiError(0, 'Cannot reach the Kivora server. Check your connection.');
  }
  const body = (await res.json().catch(() => ({}))) as { error?: string };
  if (!res.ok) throw new AdminApiError(res.status, body.error || `Request failed (${res.status}).`);
  return body as T;
}

/**
 * Loads admin data and keeps it current: it reloads every `liveMs` while the
 * tab is visible, when the tab regains focus and when the connection returns.
 * Each reload replaces the whole list, so entries are never duplicated.
 */
export function useAdminQuery<T>(path: string | null, liveMs = 10_000) {
  return useQuery<T, AdminApiError>({
    queryKey: ['admin', path],
    queryFn: () => adminFetch<T>(path!),
    enabled: !!path,
    refetchInterval: liveMs,
    refetchIntervalInBackground: false,
    refetchOnWindowFocus: true,
    refetchOnReconnect: true,
    placeholderData: keepPreviousData,
    retry: (n, e) => e.status !== 401 && e.status !== 403 && e.status !== 404 && n < 2,
  });
}

// Response shapes (mirrors src/lib/server/admin-data.ts).

export interface MembershipView {
  state: MembershipState;
  branchId: string | null;
  branchName: string | null;
  otherBranchIds: string[];
  since: string | null;
}

export interface UserSummary {
  id: string;
  name: string;
  email: string;
  memberId: string | null;
  accountStatus: string;
  registeredAt: string;
  membership: MembershipView;
}

export interface ActivityItem {
  key: string;
  kind: 'registered' | 'requested' | 'approved' | 'rejected' | 'left' | 'branch_created';
  at: string;
  userId: string | null;
  userName: string | null;
  branchId: string | null;
  branchName: string | null;
}

export interface DashboardData {
  totals: {
    totalUsers: number;
    newThisWeek: number;
    newToday: number;
    inBranch: number;
    notInBranch: number;
    pendingRequests: number;
    approvedThisWeek: number;
  };
  latestUsers: UserSummary[];
  activity: ActivityItem[];
  generatedAt: string;
}

export interface UsersPage {
  users: UserSummary[];
  total: number;
  page: number;
  pageSize: number;
}

export interface UserDetail {
  user: {
    id: string;
    name: string;
    email: string;
    memberId: string | null;
    accountStatus: string;
    registeredAt: string;
    deactivatedAt: string | null;
    emailVerified: boolean | null;
    lastSignInAt: string | null;
  };
  membership: MembershipView;
  branches: { id: string; branchId: string; branchName: string; role: string; active: boolean; from: string; to: string | null }[];
  requests: { id: string; branchId: string; branchName: string; status: string; sentAt: string; decidedAt: string | null; reason: string | null }[];
}

export interface BranchRow {
  id: string;
  name: string;
  branchCode: string | null;
  inviteCodes: string[];
  members: number;
  admins: number;
  pendingRequests: number;
  approvedThisWeek: number;
  createdAt: string;
}

interface Person { userId: string; name: string; email: string; memberId: string | null }

export interface BranchDetail {
  branch: { id: string; name: string; branchCode: string | null; organization: string | null; createdAt: string };
  members: (Person & { role: string; since: string })[];
  pending: (Person & { requestId: string; status: string; sentAt: string })[];
  recentlyApproved: (Person & { requestId: string; approvedAt: string })[];
  recentlyLeft: (Person & { role: string; leftAt: string })[];
  inviteCodes: { code: string; usedCount: number; maxUses: number; expiresAt: string; live: boolean; revoked: boolean }[];
}

export interface RequestsPage {
  requests: {
    id: string;
    userId: string;
    name: string;
    email: string;
    memberId: string | null;
    branchId: string;
    branchName: string;
    status: string;
    sentAt: string;
    decidedAt: string | null;
    reason: string | null;
  }[];
  total: number;
  page: number;
  pageSize: number;
  status: string;
}

export interface MeData {
  email: string;
  name: string | null;
  admins: string[];
}
