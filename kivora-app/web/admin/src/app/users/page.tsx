'use client';

import React, { useEffect, useState } from 'react';
import { Search, X } from 'lucide-react';
import { useAdminQuery, type UsersPage } from '@/lib/admin/api';
import { Card, Empty, ErrorNote, LiveStatus, Loading, PageHeader, Pager } from '@/components/admin/ui';
import { UserList } from '@/components/admin/user-list';

const PAGE_SIZE = 25;

export default function UsersPageView() {
  const [input, setInput] = useState('');
  const [q, setQ] = useState('');
  const [page, setPage] = useState(1);

  // Search after a short pause in typing, not on every key.
  useEffect(() => {
    const t = setTimeout(() => {
      setQ(input.trim());
      setPage(1);
    }, 300);
    return () => clearTimeout(t);
  }, [input]);

  const params = new URLSearchParams({ page: String(page), pageSize: String(PAGE_SIZE) });
  if (q) params.set('q', q);
  const query = useAdminQuery<UsersPage>(`/api/admin/users?${params}`, 20_000);
  const data = query.data;

  return (
    <div className="space-y-6">
      <PageHeader
        title="Users"
        subtitle="Everyone with a Kivora account, newest first."
        right={<LiveStatus updatedAt={query.dataUpdatedAt} fetching={query.isFetching} failed={query.isError} />}
      />

      <div className="relative max-w-xl">
        <Search className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-slate-400" />
        <input
          type="search"
          value={input}
          onChange={(e) => setInput(e.target.value)}
          placeholder="Search by name, email or member ID"
          aria-label="Search users"
          className="w-full rounded-xl border border-slate-300 bg-white py-2.5 pl-9 pr-9 text-sm focus:border-teal-500 focus:outline-none focus:ring-2 focus:ring-teal-500/30"
        />
        {input && (
          <button type="button" aria-label="Clear search" onClick={() => setInput('')} className="absolute right-2 top-1/2 -translate-y-1/2 rounded-lg p-1 text-slate-400 hover:text-slate-600">
            <X className="h-4 w-4" />
          </button>
        )}
      </div>

      <ErrorNote error={query.error} onRetry={() => void query.refetch()} stale={!!data} />

      <Card>
        {!data && query.isPending ? (
          <Loading />
        ) : !data || data.users.length === 0 ? (
          <Empty>{q ? `No users match “${q}”.` : 'No one has registered yet.'}</Empty>
        ) : (
          <>
            <UserList users={data.users} showAccount dim={query.isFetching && query.isPlaceholderData} />
            <Pager page={data.page} pageSize={data.pageSize} total={data.total} onPage={setPage} />
          </>
        )}
      </Card>
    </div>
  );
}
