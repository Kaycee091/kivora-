'use client';

import React from 'react';
import Link from 'next/link';
import type { UserSummary } from '@/lib/admin/api';
import { AccountBadge, MembershipCell, When, td, th } from './ui';

/**
 * Users with their branch status: a table on wider screens, a stacked list on
 * phones so the branch status is never pushed off screen by a long email.
 */
export function UserList({ users, showAccount = false, dim = false }: { users: UserSummary[]; showAccount?: boolean; dim?: boolean }) {
  return (
    <div className={dim ? 'opacity-60 transition-opacity' : 'transition-opacity'}>
      {/* Phones */}
      <ul className="divide-y divide-slate-100 sm:hidden">
        {users.map((u) => (
          <li key={u.id} className="px-4 py-3">
            <div className="flex items-start justify-between gap-3">
              <div className="min-w-0">
                <Link href={`/users/${u.id}`} className="font-medium text-slate-900 hover:text-teal-700 hover:underline">
                  {u.name}
                </Link>
                <div className="truncate text-xs text-slate-500">{u.email}</div>
              </div>
              <When iso={u.registeredAt} className="shrink-0 text-xs text-slate-500" />
            </div>
            <div className="mt-2 flex flex-wrap items-end justify-between gap-2">
              <MembershipCell m={u.membership} />
              <span className="font-mono text-xs text-slate-500">ID {u.memberId ?? '—'}</span>
            </div>
            {showAccount && u.accountStatus !== 'active' && (
              <div className="mt-2">
                <AccountBadge status={u.accountStatus} />
              </div>
            )}
          </li>
        ))}
      </ul>

      {/* Tablets and computers */}
      <div className="hidden overflow-x-auto sm:block">
        <table className="w-full text-sm">
          <thead className="border-b border-slate-100 bg-slate-50">
            <tr>
              <th className={th}>User</th>
              <th className={th}>Member ID</th>
              <th className={th}>Registered</th>
              {showAccount && <th className={`${th} hidden lg:table-cell`}>Account</th>}
              <th className={th}>Branch</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100">
            {users.map((u) => (
              <tr key={u.id} className="hover:bg-slate-50">
                <td className={td}>
                  <Link href={`/users/${u.id}`} className="font-medium text-slate-900 hover:text-teal-700 hover:underline">
                    {u.name}
                  </Link>
                  <div className="max-w-[14rem] truncate text-xs text-slate-500 lg:max-w-[18rem]">{u.email}</div>
                </td>
                <td className={`${td} font-mono text-slate-700`}>{u.memberId ?? '—'}</td>
                <td className={`${td} text-slate-600`}>
                  <When iso={u.registeredAt} />
                </td>
                {showAccount && (
                  <td className={`${td} hidden lg:table-cell`}>
                    <AccountBadge status={u.accountStatus} />
                  </td>
                )}
                <td className={td}>
                  <MembershipCell m={u.membership} />
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}
