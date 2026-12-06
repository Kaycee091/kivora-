'use client';

import React, { useState } from 'react';
import Link from 'next/link';
import { useAdminQuery, type RequestsPage } from '@/lib/admin/api';
import { cn } from '@/lib/utils';
import { Card, Empty, ErrorNote, LiveStatus, Loading, PageHeader, Pager, RequestBadge, When, td, th } from '@/components/admin/ui';

const FILTERS = [
  { key: 'open', label: 'Waiting' },
  { key: 'approved', label: 'Approved' },
  { key: 'rejected', label: 'Rejected' },
  { key: 'cancelled', label: 'Cancelled' },
  { key: 'all', label: 'All' },
] as const;

export default function RequestsPageView() {
  const [status, setStatus] = useState<(typeof FILTERS)[number]['key']>('open');
  const [page, setPage] = useState(1);
  const q = useAdminQuery<RequestsPage>(`/api/admin/requests?status=${status}&page=${page}&pageSize=25`);
  const d = q.data;

  return (
    <div className="space-y-6">
      <PageHeader
        title="Membership requests"
        subtitle="Requests to join a branch. Branch admins approve or reject them in the Kivora app."
        right={<LiveStatus updatedAt={q.dataUpdatedAt} fetching={q.isFetching} failed={q.isError} />}
      />

      <div className="flex flex-wrap gap-2" role="tablist" aria-label="Request status">
        {FILTERS.map((f) => (
          <button
            key={f.key}
            type="button"
            role="tab"
            aria-selected={status === f.key}
            onClick={() => {
              setStatus(f.key);
              setPage(1);
            }}
            className={cn(
              'rounded-full px-4 py-1.5 text-sm font-medium ring-1 ring-inset transition-colors',
              status === f.key ? 'bg-teal-600 text-white ring-teal-600' : 'bg-white text-slate-700 ring-slate-200 hover:bg-slate-50',
            )}
          >
            {f.label}
          </button>
        ))}
      </div>

      <ErrorNote error={q.error} onRetry={() => void q.refetch()} stale={!!d} />

      <Card>
        {!d && q.isPending ? (
          <Loading />
        ) : !d || d.requests.length === 0 ? (
          <Empty>{status === 'open' ? 'No requests are waiting for approval.' : 'No requests here.'}</Empty>
        ) : (
          <>
            <ul className="divide-y divide-slate-100 sm:hidden">
              {d.requests.map((r) => (
                <li key={r.id} className="px-4 py-3">
                  <div className="flex items-start justify-between gap-3">
                    <div className="min-w-0">
                      <Link href={`/users/${r.userId}`} className="font-medium text-slate-900 hover:text-teal-700 hover:underline">{r.name}</Link>
                      <div className="truncate text-xs text-slate-500">{r.email}</div>
                    </div>
                    <RequestBadge status={r.status} />
                  </div>
                  <div className="mt-1 flex items-center justify-between gap-2 text-xs text-slate-500">
                    <Link href={`/branches/${r.branchId}`} className="truncate hover:text-teal-700 hover:underline">{r.branchName}</Link>
                    <span className="shrink-0">sent <When iso={r.sentAt} /></span>
                  </div>
                  {r.reason && <div className="mt-1 text-xs text-slate-500">{r.reason}</div>}
                </li>
              ))}
            </ul>
            <div className="hidden overflow-x-auto sm:block">
              <table className="w-full text-sm">
                <thead className="border-b border-slate-100 bg-slate-50">
                  <tr>
                    <th className={th}>User</th>
                    <th className={th}>Branch</th>
                    <th className={th}>Status</th>
                    <th className={th}>Sent</th>
                    <th className={`${th} hidden md:table-cell`}>Decided</th>
                  </tr>
                </thead>
                <tbody className={`divide-y divide-slate-100 ${q.isFetching && q.isPlaceholderData ? 'opacity-60' : ''}`}>
                  {d.requests.map((r) => (
                    <tr key={r.id} className="hover:bg-slate-50">
                      <td className={td}>
                        <Link href={`/users/${r.userId}`} className="font-medium text-slate-900 hover:text-teal-700 hover:underline">{r.name}</Link>
                        <div className="max-w-[14rem] truncate text-xs text-slate-500">
                          {r.email}
                          {r.memberId && <span className="font-mono"> · {r.memberId}</span>}
                        </div>
                      </td>
                      <td className={td}>
                        <Link href={`/branches/${r.branchId}`} className="hover:text-teal-700 hover:underline">{r.branchName}</Link>
                        {r.reason && <div className="text-xs text-slate-500">{r.reason}</div>}
                      </td>
                      <td className={td}>
                        <RequestBadge status={r.status} />
                      </td>
                      <td className={`${td} text-slate-600`}><When iso={r.sentAt} /></td>
                      <td className={`${td} hidden text-slate-600 md:table-cell`}><When iso={r.decidedAt} /></td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <Pager page={d.page} pageSize={d.pageSize} total={d.total} onPage={setPage} />
          </>
        )}
      </Card>
    </div>
  );
}
