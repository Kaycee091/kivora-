'use client';

import React, { useState } from 'react';
import Link from 'next/link';
import { Search } from 'lucide-react';
import { useAdminQuery, type BranchRow } from '@/lib/admin/api';
import { Card, Empty, ErrorNote, LiveStatus, Loading, PageHeader, Pill, When, td, th } from '@/components/admin/ui';

export default function BranchesPage() {
  const q = useAdminQuery<{ branches: BranchRow[] }>('/api/admin/branches', 20_000);
  const [filter, setFilter] = useState('');
  const term = filter.trim().toLowerCase();
  const rows = (q.data?.branches ?? []).filter(
    (b) => !term || b.name.toLowerCase().includes(term) || (b.branchCode ?? '').toLowerCase().includes(term) || b.inviteCodes.some((c) => c.toLowerCase().includes(term)),
  );

  return (
    <div className="space-y-6">
      <PageHeader
        title="Branches"
        subtitle="Members, requests waiting for approval and recent approvals in each branch."
        right={<LiveStatus updatedAt={q.dataUpdatedAt} fetching={q.isFetching} failed={q.isError} />}
      />

      <div className="relative max-w-md">
        <Search className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-slate-400" />
        <input
          type="search"
          value={filter}
          onChange={(e) => setFilter(e.target.value)}
          placeholder="Find a branch by name or code"
          aria-label="Find a branch"
          className="w-full rounded-xl border border-slate-300 bg-white py-2.5 pl-9 pr-3 text-sm focus:border-teal-500 focus:outline-none focus:ring-2 focus:ring-teal-500/30"
        />
      </div>

      <ErrorNote error={q.error} onRetry={() => void q.refetch()} stale={!!q.data} />

      <Card>
        {!q.data && q.isPending ? (
          <Loading />
        ) : rows.length === 0 ? (
          <Empty>{term ? 'No branch matches that search.' : 'No branches yet.'}</Empty>
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full text-sm">
              <thead className="border-b border-slate-100 bg-slate-50">
                <tr>
                  <th className={th}>Branch</th>
                  <th className={`${th} hidden md:table-cell`}>Codes</th>
                  <th className={`${th} text-right`}>Members</th>
                  <th className={`${th} text-right`}>Waiting</th>
                  <th className={`${th} hidden text-right sm:table-cell`}>Approved (7 days)</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {rows.map((b) => (
                  <tr key={b.id} className="hover:bg-slate-50">
                    <td className={td}>
                      <Link href={`/branches/${b.id}`} className="font-medium text-slate-900 hover:text-teal-700 hover:underline">{b.name}</Link>
                      <div className="text-xs text-slate-500">
                        {b.admins} admin{b.admins === 1 ? '' : 's'} · created <When iso={b.createdAt} />
                      </div>
                    </td>
                    <td className={`${td} hidden md:table-cell`}>
                      <div className="flex flex-wrap gap-1">
                        {b.branchCode && <Pill className="bg-slate-100 font-mono text-slate-700 ring-slate-200">{b.branchCode}</Pill>}
                        {b.inviteCodes.map((c) => (
                          <Pill key={c} className="bg-teal-50 font-mono text-teal-800 ring-teal-200">{c}</Pill>
                        ))}
                        {!b.branchCode && b.inviteCodes.length === 0 && <span className="text-xs text-slate-400">No active code</span>}
                      </div>
                    </td>
                    <td className={`${td} text-right font-semibold tabular-nums`}>{b.members.toLocaleString()}</td>
                    <td className={`${td} text-right tabular-nums`}>
                      {b.pendingRequests > 0 ? <Pill className="bg-amber-50 text-amber-800 ring-amber-200">{b.pendingRequests}</Pill> : <span className="text-slate-400">0</span>}
                    </td>
                    <td className={`${td} hidden text-right tabular-nums text-slate-600 sm:table-cell`}>{b.approvedThisWeek}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </Card>
    </div>
  );
}
