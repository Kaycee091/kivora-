'use client';

import React from 'react';
import Link from 'next/link';
import { useParams } from 'next/navigation';
import { ArrowLeft } from 'lucide-react';
import { useAdminQuery, type BranchDetail } from '@/lib/admin/api';
import { isAdminRole } from '@/lib/admin/membership';
import { Card, Empty, ErrorNote, LiveStatus, Loading, PageHeader, Pill, RequestBadge, When, formatDateTime, td, th } from '@/components/admin/ui';

function PersonCell({ p }: { p: { userId: string; name: string; email: string; memberId: string | null } }) {
  return (
    <>
      <Link href={`/users/${p.userId}`} className="font-medium text-slate-900 hover:text-teal-700 hover:underline">{p.name}</Link>
      <div className="max-w-[16rem] truncate text-xs text-slate-500">
        {p.email}
        {p.memberId && <span className="font-mono"> · {p.memberId}</span>}
      </div>
    </>
  );
}

export default function BranchDetailPage() {
  const { id } = useParams<{ id: string }>();
  const q = useAdminQuery<BranchDetail>(`/api/admin/branches/${id}`, 15_000);
  const d = q.data;
  const members = d?.members.filter((m) => !isAdminRole(m.role)) ?? [];
  const admins = d?.members.filter((m) => isAdminRole(m.role)) ?? [];

  return (
    <div className="space-y-6">
      <Link href="/branches" className="inline-flex items-center gap-1 text-sm text-slate-600 hover:text-teal-700">
        <ArrowLeft className="h-4 w-4" /> Branches
      </Link>

      <ErrorNote error={q.error} onRetry={q.error?.status === 404 ? undefined : () => void q.refetch()} stale={!!d} />
      {!d && q.isPending && <Loading />}

      {d && (
        <>
          <PageHeader
            title={d.branch.name}
            subtitle={[d.branch.organization, `created ${formatDateTime(d.branch.createdAt)}`].filter(Boolean).join(' · ')}
            right={<LiveStatus updatedAt={q.dataUpdatedAt} fetching={q.isFetching} failed={q.isError} />}
          />

          <div className="grid grid-cols-2 gap-4 lg:grid-cols-4">
            <Mini label="Members" value={members.length} />
            <Mini label="Admins" value={admins.length} />
            <Mini label="Waiting for approval" value={d.pending.length} />
            <Mini
              label={d.branch.branchCode ? 'Branch code' : 'Invite code'}
              value={d.branch.branchCode ?? d.inviteCodes.find((c) => c.live)?.code ?? 'None active'}
              mono
            />
          </div>

          <div className="grid grid-cols-1 gap-6 lg:grid-cols-2">
            <Card title={`Waiting for approval (${d.pending.length})`}>
              {d.pending.length === 0 ? (
                <Empty>No requests are waiting.</Empty>
              ) : (
                <ul className="divide-y divide-slate-100 text-sm">
                  {d.pending.map((p) => (
                    <li key={p.requestId} className="flex items-start justify-between gap-3 px-5 py-3">
                      <div className="min-w-0"><PersonCell p={p} /></div>
                      <div className="flex flex-col items-end gap-1">
                        <RequestBadge status={p.status} />
                        <When iso={p.sentAt} className="text-xs text-slate-500" />
                      </div>
                    </li>
                  ))}
                </ul>
              )}
            </Card>

            <Card title="Recently approved">
              {d.recentlyApproved.length === 0 ? (
                <Empty>No one has been approved yet.</Empty>
              ) : (
                <ul className="divide-y divide-slate-100 text-sm">
                  {d.recentlyApproved.map((p) => (
                    <li key={p.requestId} className="flex items-start justify-between gap-3 px-5 py-3">
                      <div className="min-w-0"><PersonCell p={p} /></div>
                      <When iso={p.approvedAt} className="text-xs text-slate-500" />
                    </li>
                  ))}
                </ul>
              )}
            </Card>
          </div>

          <Card title={`Current members (${d.members.length})`}>
            {d.members.length === 0 ? (
              <Empty>No current members.</Empty>
            ) : (
              <div className="max-h-[32rem] overflow-auto">
                <table className="w-full text-sm">
                  <thead className="sticky top-0 border-b border-slate-100 bg-slate-50">
                    <tr>
                      <th className={th}>Member</th>
                      <th className={th}>Role</th>
                      <th className={`${th} hidden sm:table-cell`}>Member since</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-slate-100">
                    {[...admins, ...members].map((m) => (
                      <tr key={`${m.userId}:${m.role}`}>
                        <td className={td}><PersonCell p={m} /></td>
                        <td className={td}>
                          {isAdminRole(m.role) ? <Pill className="bg-indigo-50 text-indigo-700 ring-indigo-200">Admin</Pill> : <span className="text-slate-600">Member</span>}
                        </td>
                        <td className={`${td} hidden text-slate-600 sm:table-cell`}>{formatDateTime(m.since)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </Card>

          <div className="grid grid-cols-1 gap-6 lg:grid-cols-2">
            <Card title="Recently left or removed">
              {d.recentlyLeft.length === 0 ? (
                <Empty>No one has left this branch.</Empty>
              ) : (
                <ul className="divide-y divide-slate-100 text-sm">
                  {d.recentlyLeft.map((p) => (
                    <li key={`${p.userId}:${p.leftAt}`} className="flex items-start justify-between gap-3 px-5 py-3">
                      <div className="min-w-0"><PersonCell p={p} /></div>
                      <When iso={p.leftAt} className="text-xs text-slate-500" />
                    </li>
                  ))}
                </ul>
              )}
            </Card>

            <Card title="Invite codes">
              {d.inviteCodes.length === 0 ? (
                <Empty>No invite codes.</Empty>
              ) : (
                <ul className="divide-y divide-slate-100 text-sm">
                  {d.inviteCodes.map((c) => (
                    <li key={c.code} className="flex items-center justify-between gap-3 px-5 py-3">
                      <div>
                        <span className="font-mono font-semibold text-slate-900">{c.code}</span>
                        <div className="text-xs text-slate-500">
                          Used {c.usedCount} of {c.maxUses} · expires {formatDateTime(c.expiresAt)}
                        </div>
                      </div>
                      {c.live ? (
                        <Pill className="bg-emerald-50 text-emerald-700 ring-emerald-200">Active</Pill>
                      ) : (
                        <Pill className="bg-slate-100 text-slate-600 ring-slate-200">{c.revoked ? 'Revoked' : 'Not usable'}</Pill>
                      )}
                    </li>
                  ))}
                </ul>
              )}
            </Card>
          </div>
        </>
      )}
    </div>
  );
}

function Mini({ label, value, mono }: { label: string; value: number | string; mono?: boolean }) {
  return (
    <div className="rounded-2xl border border-slate-200 bg-white p-4 shadow-sm">
      <div className="text-xs font-semibold uppercase tracking-wide text-slate-500">{label}</div>
      <div className={`mt-1 text-2xl font-bold text-slate-900 ${mono ? 'font-mono text-lg' : 'tabular-nums'}`}>
        {typeof value === 'number' ? value.toLocaleString() : value}
      </div>
    </div>
  );
}
