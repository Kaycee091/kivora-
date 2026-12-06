// Shared by the admin API and pages: how a person's branch membership is
// described. Registering a Kivora account and joining a branch are separate
// events, so "not joined yet" is a normal state, not an error.

export type MembershipState =
  | 'in_branch' // active member of a branch
  | 'branch_admin' // runs a branch
  | 'pending' // asked to join, waiting for a branch admin
  | 'rejected' // last request was not accepted
  | 'removed' // was a member, left or was removed
  | 'not_joined'; // registered, never in a branch

export interface AssignmentRow {
  id: string;
  user_id: string;
  branch_id: string;
  role: string;
  is_active: boolean;
  created_at: string;
  effective_from?: string | null;
  effective_to?: string | null;
}

export interface RequestRow {
  id: string;
  user_id: string;
  branch_id: string;
  status: string;
  created_at: string;
  reviewed_at?: string | null;
  decision_reason?: string | null;
}

export interface Membership {
  state: MembershipState;
  branchId: string | null;
  /** Other branches the person is active in (admins can run several). */
  otherBranchIds: string[];
  /** When the current state began, when known. */
  since: string | null;
}

const ADMIN_ROLES = new Set(['branch_manager', 'branch_admin', 'web_admin']);
const OPEN = new Set(['pending', 'needs_information']);

export const isAdminRole = (role: string) => ADMIN_ROLES.has(role);

const newest = <T>(rows: T[], at: (r: T) => string | null | undefined): T | undefined =>
  [...rows].sort((a, b) => Date.parse(at(b) ?? '') - Date.parse(at(a) ?? ''))[0];

/** Works out one person's membership from their assignments and requests. */
export function deriveMembership(assignments: AssignmentRow[], requests: RequestRow[]): Membership {
  const active = assignments.filter((a) => a.is_active);
  if (active.length > 0) {
    // An admin role outranks a member role; otherwise the newest assignment.
    const sorted = [...active].sort(
      (a, b) =>
        Number(isAdminRole(b.role)) - Number(isAdminRole(a.role)) ||
        Date.parse(b.effective_from ?? b.created_at) - Date.parse(a.effective_from ?? a.created_at),
    );
    const main = sorted[0];
    return {
      state: isAdminRole(main.role) ? 'branch_admin' : 'in_branch',
      branchId: main.branch_id,
      otherBranchIds: [...new Set(sorted.slice(1).map((a) => a.branch_id))].filter((id) => id !== main.branch_id),
      since: main.effective_from ?? main.created_at,
    };
  }

  const open = newest(requests.filter((r) => OPEN.has(r.status)), (r) => r.created_at);
  if (open) return { state: 'pending', branchId: open.branch_id, otherBranchIds: [], since: open.created_at };

  const ended = newest(assignments, (a) => a.effective_to ?? a.created_at);
  const lastRequest = newest(requests, (r) => r.reviewed_at ?? r.created_at);
  const endedAt = ended ? Date.parse(ended.effective_to ?? ended.created_at) : -Infinity;
  const lastAt = lastRequest ? Date.parse(lastRequest.reviewed_at ?? lastRequest.created_at) : -Infinity;

  if (lastRequest && lastRequest.status === 'rejected' && lastAt >= endedAt) {
    return {
      state: 'rejected',
      branchId: lastRequest.branch_id,
      otherBranchIds: [],
      since: lastRequest.reviewed_at ?? lastRequest.created_at,
    };
  }
  if (ended) {
    return { state: 'removed', branchId: ended.branch_id, otherBranchIds: [], since: ended.effective_to ?? null };
  }
  // An approved request with no assignment row at all (data from before
  // assignments were kept): treat as no longer in the branch.
  if (lastRequest && lastRequest.status === 'approved') {
    return { state: 'removed', branchId: lastRequest.branch_id, otherBranchIds: [], since: null };
  }
  return { state: 'not_joined', branchId: null, otherBranchIds: [], since: null };
}

export const MEMBERSHIP_LABEL: Record<MembershipState, string> = {
  in_branch: 'Member',
  branch_admin: 'Branch admin',
  pending: 'Waiting for approval',
  rejected: 'Not accepted',
  removed: 'No longer a member',
  not_joined: 'Not joined a branch',
};

export const REQUEST_STATUS_LABEL: Record<string, string> = {
  pending: 'Pending',
  needs_information: 'Needs information',
  approved: 'Approved',
  rejected: 'Rejected',
  cancelled: 'Cancelled',
};

export const ACCOUNT_STATUS_LABEL: Record<string, string> = {
  active: 'Active',
  suspended: 'Suspended',
  pending_verification: 'Pending verification',
  archived: 'Archived',
  deactivated: 'Deactivated',
};
