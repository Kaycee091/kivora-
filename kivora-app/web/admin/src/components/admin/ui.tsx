'use client';

import React from 'react';
import Link from 'next/link';
import { AlertCircle, ChevronLeft, ChevronRight, Loader2, RefreshCw } from 'lucide-react';
import { cn } from '@/lib/utils';
import {
  ACCOUNT_STATUS_LABEL,
  MEMBERSHIP_LABEL,
  REQUEST_STATUS_LABEL,
  type MembershipState,
} from '@/lib/admin/membership';
import type { AdminApiError, MembershipView } from '@/lib/admin/api';

// ------------------------------------------------------------------ layout

export function PageHeader({ title, subtitle, right }: { title: string; subtitle?: string; right?: React.ReactNode }) {
  return (
    <div className="flex flex-col gap-3 sm:flex-row sm:items-end sm:justify-between">
      <div>
        <h1 className="text-xl font-bold tracking-tight text-slate-900 sm:text-2xl">{title}</h1>
        {subtitle && <p className="mt-1 text-sm text-slate-500">{subtitle}</p>}
      </div>
      {right}
    </div>
  );
}

export function Card({ title, action, children, className }: { title?: string; action?: React.ReactNode; children: React.ReactNode; className?: string }) {
  return (
    <section className={cn('overflow-hidden rounded-2xl border border-slate-200 bg-white shadow-sm', className)}>
      {(title || action) && (
        <div className="flex items-center justify-between gap-3 border-b border-slate-100 px-5 py-4">
          {title && <h2 className="text-sm font-semibold text-slate-900">{title}</h2>}
          {action}
        </div>
      )}
      {children}
    </section>
  );
}

export function StatCard({ label, value, hint, icon: Icon, tone = 'teal', href }: {
  label: string;
  value: number | string;
  hint?: string;
  icon: React.ComponentType<{ className?: string }>;
  tone?: 'teal' | 'blue' | 'amber' | 'slate';
  href?: string;
}) {
  const tones = {
    teal: 'bg-teal-50 text-teal-700',
    blue: 'bg-blue-50 text-blue-700',
    amber: 'bg-amber-50 text-amber-700',
    slate: 'bg-slate-100 text-slate-700',
  };
  const body = (
    <div className="flex h-full flex-col justify-between rounded-2xl border border-slate-200 bg-white p-4 shadow-sm transition-colors hover:border-slate-300 sm:p-5">
      <div className="flex items-center justify-between gap-2">
        <span className="text-[11px] font-semibold uppercase tracking-wide text-slate-500 sm:text-xs">{label}</span>
        <span className={cn('hidden rounded-xl p-2 sm:inline-flex', tones[tone])}>
          <Icon className="h-5 w-5" />
        </span>
      </div>
      <div className="mt-2 text-2xl font-extrabold tabular-nums text-slate-900 sm:mt-3 sm:text-3xl">{typeof value === 'number' ? value.toLocaleString() : value}</div>
      {hint && <div className="mt-1 text-xs text-slate-500">{hint}</div>}
    </div>
  );
  return href ? <Link href={href} className="block focus:outline-none focus:ring-2 focus:ring-teal-500 rounded-2xl">{body}</Link> : body;
}

// ------------------------------------------------------------------ badges

const MEMBERSHIP_TONE: Record<MembershipState, string> = {
  in_branch: 'bg-emerald-50 text-emerald-700 ring-emerald-200',
  branch_admin: 'bg-indigo-50 text-indigo-700 ring-indigo-200',
  pending: 'bg-amber-50 text-amber-800 ring-amber-200',
  rejected: 'bg-red-50 text-red-700 ring-red-200',
  removed: 'bg-slate-100 text-slate-600 ring-slate-200',
  not_joined: 'bg-sky-50 text-sky-700 ring-sky-200',
};

export function Pill({ className, children }: { className?: string; children: React.ReactNode }) {
  return <span className={cn('inline-flex items-center whitespace-nowrap rounded-full px-2.5 py-0.5 text-xs font-medium ring-1 ring-inset', className)}>{children}</span>;
}

export function MembershipBadge({ state }: { state: MembershipState }) {
  return <Pill className={MEMBERSHIP_TONE[state]}>{MEMBERSHIP_LABEL[state]}</Pill>;
}

/** Membership badge plus the branch it refers to. */
export function MembershipCell({ m }: { m: MembershipView }) {
  return (
    <div className="flex flex-col items-start gap-1">
      <MembershipBadge state={m.state} />
      {m.branchName && m.branchId && (
        <Link href={`/branches/${m.branchId}`} className="text-xs text-slate-600 hover:text-teal-700 hover:underline">
          {m.state === 'removed' || m.state === 'rejected' ? `was: ${m.branchName}` : m.branchName}
          {m.otherBranchIds.length > 0 && ` +${m.otherBranchIds.length}`}
        </Link>
      )}
    </div>
  );
}

export function AccountBadge({ status }: { status: string }) {
  const tone =
    status === 'active' ? 'bg-emerald-50 text-emerald-700 ring-emerald-200'
    : status === 'deactivated' || status === 'suspended' ? 'bg-red-50 text-red-700 ring-red-200'
    : 'bg-slate-100 text-slate-600 ring-slate-200';
  return <Pill className={tone}>{ACCOUNT_STATUS_LABEL[status] ?? status}</Pill>;
}

export function RequestBadge({ status }: { status: string }) {
  const tone =
    status === 'approved' ? 'bg-emerald-50 text-emerald-700 ring-emerald-200'
    : status === 'rejected' ? 'bg-red-50 text-red-700 ring-red-200'
    : status === 'cancelled' ? 'bg-slate-100 text-slate-600 ring-slate-200'
    : 'bg-amber-50 text-amber-800 ring-amber-200';
  return <Pill className={tone}>{REQUEST_STATUS_LABEL[status] ?? status}</Pill>;
}

// ------------------------------------------------------------------- dates

export function formatDateTime(iso: string | null | undefined): string {
  if (!iso) return '—';
  return new Date(iso).toLocaleString(undefined, { day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit' });
}

export function relativeTime(iso: string, now = Date.now()): string {
  const s = Math.round((now - Date.parse(iso)) / 1000);
  if (s < 45) return 'just now';
  const m = Math.round(s / 60);
  if (m < 60) return `${m} min ago`;
  const h = Math.round(m / 60);
  if (h < 24) return `${h} h ago`;
  const d = Math.round(h / 24);
  if (d < 30) return `${d} day${d === 1 ? '' : 's'} ago`;
  return new Date(iso).toLocaleDateString(undefined, { day: 'numeric', month: 'short', year: 'numeric' });
}

/** Relative time with the exact date and time on hover. */
export function When({ iso, className }: { iso: string | null | undefined; className?: string }) {
  if (!iso) return <span className={className}>—</span>;
  return (
    <time dateTime={iso} title={formatDateTime(iso)} className={cn('whitespace-nowrap', className)}>
      {relativeTime(iso)}
    </time>
  );
}

// ------------------------------------------------------------------ states

export function Loading({ label = 'Loading…' }: { label?: string }) {
  return (
    <div className="flex items-center justify-center gap-2 px-5 py-10 text-sm text-slate-500" role="status">
      <Loader2 className="h-4 w-4 animate-spin" /> {label}
    </div>
  );
}

export function Empty({ children }: { children: React.ReactNode }) {
  return <div className="px-5 py-10 text-center text-sm text-slate-500">{children}</div>;
}

export function ErrorNote({ error, onRetry, stale }: { error: AdminApiError | null; onRetry?: () => void; stale?: boolean }) {
  if (!error) return null;
  return (
    <div className="flex flex-wrap items-center gap-3 rounded-xl border border-red-200 bg-red-50 px-4 py-3 text-sm text-red-800" role="alert">
      <AlertCircle className="h-4 w-4 shrink-0" />
      <span className="flex-1">
        {error.message}
        {stale && ' Showing the last data that loaded.'}
      </span>
      {onRetry && (
        <button type="button" onClick={onRetry} className="inline-flex items-center gap-1 rounded-lg bg-white px-3 py-1.5 text-xs font-semibold text-red-700 ring-1 ring-red-200 hover:bg-red-100">
          <RefreshCw className="h-3.5 w-3.5" /> Try again
        </button>
      )}
    </div>
  );
}

/** "Live" dot with the time of the last successful load. */
export function LiveStatus({ updatedAt, fetching, failed }: { updatedAt: number; fetching: boolean; failed: boolean }) {
  return (
    <span className="inline-flex items-center gap-2 text-xs text-slate-500" aria-live="polite">
      <span className={cn('h-2 w-2 rounded-full', failed ? 'bg-red-500' : 'bg-emerald-500', fetching && !failed && 'animate-pulse')} />
      {failed ? 'Not updating' : 'Live'}
      {updatedAt > 0 && <span className="hidden sm:inline">· updated {new Date(updatedAt).toLocaleTimeString()}</span>}
    </span>
  );
}

export function Pager({ page, pageSize, total, onPage }: { page: number; pageSize: number; total: number; onPage: (p: number) => void }) {
  const pages = Math.max(1, Math.ceil(total / pageSize));
  if (total <= pageSize) return null;
  return (
    <div className="flex items-center justify-between gap-3 border-t border-slate-100 px-5 py-3 text-sm text-slate-600">
      <span>
        {((page - 1) * pageSize + 1).toLocaleString()}–{Math.min(page * pageSize, total).toLocaleString()} of {total.toLocaleString()}
      </span>
      <div className="flex gap-2">
        <button type="button" disabled={page <= 1} onClick={() => onPage(page - 1)} className="inline-flex items-center gap-1 rounded-lg border border-slate-200 px-3 py-1.5 disabled:opacity-40 hover:bg-slate-50">
          <ChevronLeft className="h-4 w-4" /> Previous
        </button>
        <button type="button" disabled={page >= pages} onClick={() => onPage(page + 1)} className="inline-flex items-center gap-1 rounded-lg border border-slate-200 px-3 py-1.5 disabled:opacity-40 hover:bg-slate-50">
          Next <ChevronRight className="h-4 w-4" />
        </button>
      </div>
    </div>
  );
}

export const th = 'px-5 py-3 text-left text-xs font-semibold uppercase tracking-wide text-slate-500';
export const td = 'px-5 py-3 align-top';
