'use client';

import React from 'react';
import Link from 'next/link';
import { ArrowRight, Building2, CheckCircle2, Clock, LogOut, UserPlus, Users, XCircle } from 'lucide-react';
import { useAdminQuery, type ActivityItem, type DashboardData } from '@/lib/admin/api';
import { Card, Empty, ErrorNote, LiveStatus, Loading, PageHeader, StatCard, When } from '@/components/admin/ui';
import { UserList } from '@/components/admin/user-list';

export default function DashboardPage() {
  const q = useAdminQuery<DashboardData>('/api/admin/dashboard');
  const d = q.data;

  return (
    <div className="space-y-6">
      <PageHeader
        title="Dashboard"
        subtitle="Who is using Kivora, who registered recently, and whether they have joined a branch."
        right={<LiveStatus updatedAt={q.dataUpdatedAt} fetching={q.isFetching} failed={q.isError} />}
      />

      <ErrorNote error={q.error} onRetry={() => void q.refetch()} stale={!!d} />

      {!d && q.isPending && <Loading />}

      {d && (
        <>
          <div className="grid grid-cols-2 gap-3 sm:gap-4 xl:grid-cols-4">
            <StatCard label="Registered users" value={d.totals.totalUsers} hint="All Kivora accounts" icon={Users} href="/users" />
            <StatCard label="New users" value={d.totals.newThisWeek} hint={`Last 7 days · ${d.totals.newToday.toLocaleString()} today`} icon={UserPlus} tone="blue" href="/users" />
            <StatCard
              label="In a branch"
              value={d.totals.inBranch}
              hint={`${d.totals.notInBranch.toLocaleString()} registered but not in a branch`}
              icon={Building2}
              tone="slate"
              href="/branches"
            />
            <StatCard
              label="Waiting for approval"
              value={d.totals.pendingRequests}
              hint={`${d.totals.approvedThisWeek.toLocaleString()} approved in the last 7 days`}
              icon={Clock}
              tone="amber"
              href="/requests"
            />
          </div>

          <div className="grid grid-cols-1 gap-6 xl:grid-cols-5">
            <Card
              title="Newest registrations"
              className="xl:col-span-3"
              action={
                <Link href="/users" className="inline-flex items-center gap-1 text-xs font-semibold text-teal-700 hover:text-teal-800">
                  All users <ArrowRight className="h-3.5 w-3.5" />
                </Link>
              }
            >
              {d.latestUsers.length === 0 ? (
                <Empty>No one has registered yet.</Empty>
              ) : (
                <UserList users={d.latestUsers} />
              )}
            </Card>

            <Card title="Recent membership activity" className="xl:col-span-2">
              {d.activity.length === 0 ? (
                <Empty>No activity yet.</Empty>
              ) : (
                <ul className="divide-y divide-slate-100">
                  {d.activity.map((a) => (
                    <ActivityRow key={a.key} a={a} />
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

const ACTIVITY: Record<ActivityItem['kind'], { icon: React.ComponentType<{ className?: string }>; tone: string; text: (a: ActivityItem) => React.ReactNode }> = {
  registered: { icon: UserPlus, tone: 'bg-blue-50 text-blue-700', text: () => <>created a Kivora account</> },
  requested: { icon: Clock, tone: 'bg-amber-50 text-amber-700', text: (a) => <>asked to join <Branch a={a} /></> },
  approved: { icon: CheckCircle2, tone: 'bg-emerald-50 text-emerald-700', text: (a) => <>was approved to join <Branch a={a} /></> },
  rejected: { icon: XCircle, tone: 'bg-red-50 text-red-700', text: (a) => <>was not accepted by <Branch a={a} /></> },
  left: { icon: LogOut, tone: 'bg-slate-100 text-slate-600', text: (a) => <>is no longer a member of <Branch a={a} /></> },
  branch_created: { icon: Building2, tone: 'bg-indigo-50 text-indigo-700', text: (a) => <>created the branch <Branch a={a} /></> },
};

function Branch({ a }: { a: ActivityItem }) {
  if (!a.branchId) return <span>a branch</span>;
  return (
    <Link href={`/branches/${a.branchId}`} className="font-medium text-slate-800 hover:text-teal-700 hover:underline">
      {a.branchName ?? 'a branch'}
    </Link>
  );
}

function ActivityRow({ a }: { a: ActivityItem }) {
  const { icon: Icon, tone, text } = ACTIVITY[a.kind];
  return (
    <li className="flex items-start gap-3 px-5 py-3 text-sm">
      <span className={`mt-0.5 rounded-lg p-1.5 ${tone}`}>
        <Icon className="h-4 w-4" />
      </span>
      <div className="min-w-0 flex-1">
        <p className="text-slate-700">
          {a.userId ? (
            <Link href={`/users/${a.userId}`} className="font-medium text-slate-900 hover:text-teal-700 hover:underline">
              {a.userName ?? 'A user'}
            </Link>
          ) : (
            <span className="font-medium text-slate-900">Someone</span>
          )}{' '}
          {text(a)}
        </p>
        <When iso={a.at} className="text-xs text-slate-500" />
      </div>
    </li>
  );
}
