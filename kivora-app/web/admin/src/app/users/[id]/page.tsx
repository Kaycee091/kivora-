'use client';

import React from 'react';
import Link from 'next/link';
import { useParams } from 'next/navigation';
import { ArrowLeft } from 'lucide-react';
import { useAdminQuery, type UserDetail } from '@/lib/admin/api';
import { isAdminRole } from '@/lib/admin/membership';
import {
  AccountBadge,
  Card,
  Empty,
  ErrorNote,
  LiveStatus,
  Loading,
  MembershipCell,
  PageHeader,
  RequestBadge,
  Pill,
  When,
  formatDateTime,
  td,
  th,
} from '@/components/admin/ui';

export default function UserDetailPage() {
  const { id } = useParams<{ id: string }>();
  const q = useAdminQuery<UserDetail>(`/api/admin/users/${id}`, 15_000);
  const d = q.data;

  return (
    <div className="space-y-6">
      <Link href="/users" className="inline-flex items-center gap-1 text-sm text-slate-600 hover:text-teal-700">
        <ArrowLeft className="h-4 w-4" /> Users
      </Link>

      <ErrorNote error={q.error} onRetry={q.error?.status === 404 ? undefined : () => void q.refetch()} stale={!!d} />
      {!d && q.isPending && <Loading />}

      {d && (
        <>
          <PageHeader
            title={d.user.name}
            subtitle={d.user.email}
            right={<LiveStatus updatedAt={q.dataUpdatedAt} fetching={q.isFetching} failed={q.isError} />}
          />

          <div className="grid grid-cols-1 gap-6 lg:grid-cols-2">
            <Card title="Account">
              <dl className="divide-y divide-slate-100 text-sm">
                <Row label="Member ID"><span className="font-mono">{d.user.memberId ?? '—'}</span></Row>
                <Row label="Registered">{formatDateTime(d.user.registeredAt)}</Row>
                <Row label="Account status">
                  <AccountBadge status={d.user.accountStatus} />
                  {d.user.deactivatedAt && <span className="ml-2 text-xs text-slate-500">since {formatDateTime(d.user.deactivatedAt)}</span>}
                </Row>
                <Row label="Email verified">{d.user.emailVerified === null ? '—' : d.user.emailVerified ? 'Yes' : 'Not yet'}</Row>
                <Row label="Last signed in">{d.user.lastSignInAt ? <When iso={d.user.lastSignInAt} /> : 'Never'}</Row>
              </dl>
            </Card>

            <Card title="Branch membership">
              <dl className="divide-y divide-slate-100 text-sm">
                <Row label="Now"><MembershipCell m={d.membership} /></Row>
                <Row label="Since">{d.membership.since ? formatDateTime(d.membership.since) : '—'}</Row>
              </dl>
              <p className="border-t border-slate-100 px-5 py-3 text-xs text-slate-500">
                Creating an account and joining a branch are separate steps. Branch admins approve or remove members in the Kivora app.
              </p>
            </Card>
          </div>

          <Card title="Branches">
            {d.branches.length === 0 ? (
              <Empty>Has not been a member of any branch.</Empty>
            ) : (
              <div className="overflow-x-auto">
                <table className="w-full text-sm">
                  <thead className="border-b border-slate-100 bg-slate-50">
                    <tr>
                      <th className={th}>Branch</th>
                      <th className={th}>Role</th>
                      <th className={th}>Status</th>
                      <th className={`${th} hidden sm:table-cell`}>From</th>
                      <th className={`${th} hidden sm:table-cell`}>Until</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-slate-100">
                    {d.branches.map((b) => (
                      <tr key={b.id}>
                        <td className={td}><Link href={`/branches/${b.branchId}`} className="font-medium hover:text-teal-700 hover:underline">{b.branchName}</Link></td>
                        <td className={`${td} text-slate-600`}>{isAdminRole(b.role) ? 'Admin' : 'Member'}</td>
                        <td className={td}>
                          {b.active ? <Pill className="bg-emerald-50 text-emerald-700 ring-emerald-200">Current</Pill> : <Pill className="bg-slate-100 text-slate-600 ring-slate-200">Ended</Pill>}
                        </td>
                        <td className={`${td} hidden text-slate-600 sm:table-cell`}>{formatDateTime(b.from)}</td>
                        <td className={`${td} hidden text-slate-600 sm:table-cell`}>{b.to ? formatDateTime(b.to) : '—'}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </Card>

          <Card title="Membership requests">
            {d.requests.length === 0 ? (
              <Empty>No requests to join a branch.</Empty>
            ) : (
              <div className="overflow-x-auto">
                <table className="w-full text-sm">
                  <thead className="border-b border-slate-100 bg-slate-50">
                    <tr>
                      <th className={th}>Branch</th>
                      <th className={th}>Status</th>
                      <th className={th}>Sent</th>
                      <th className={`${th} hidden sm:table-cell`}>Decided</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-slate-100">
                    {d.requests.map((r) => (
                      <tr key={r.id}>
                        <td className={td}>
                          <Link href={`/branches/${r.branchId}`} className="font-medium hover:text-teal-700 hover:underline">{r.branchName}</Link>
                          {r.reason && <div className="text-xs text-slate-500">{r.reason}</div>}
                        </td>
                        <td className={td}><RequestBadge status={r.status} /></td>
                        <td className={`${td} text-slate-600`}>{formatDateTime(r.sentAt)}</td>
                        <td className={`${td} hidden text-slate-600 sm:table-cell`}>{r.decidedAt ? formatDateTime(r.decidedAt) : '—'}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </Card>
        </>
      )}
    </div>
  );
}

function Row({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div className="flex items-start justify-between gap-4 px-5 py-3">
      <dt className="text-slate-500">{label}</dt>
      <dd className="text-right text-slate-900">{children}</dd>
    </div>
  );
}
