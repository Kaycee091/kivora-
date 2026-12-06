'use client';

import React, { useEffect, useState } from 'react';
import { CheckCircle2, LogOut, XCircle } from 'lucide-react';
import { useMe } from '@/components/admin/shell';
import { Card, PageHeader } from '@/components/admin/ui';

interface Health { label: string; ok: boolean | null; detail: string }

export default function SettingsPage() {
  const { me, signOut } = useMe();
  const [health, setHealth] = useState<Health[]>([
    { label: 'Email (codes and notices)', ok: null, detail: 'Checking…' },
    { label: 'Phone notifications', ok: null, detail: 'Checking…' },
  ]);

  useEffect(() => {
    let alive = true;
    const get = async (path: string) => {
      try {
        const r = await fetch(path, { cache: 'no-store' });
        return (await r.json()) as Record<string, unknown>;
      } catch {
        return null;
      }
    };
    void Promise.all([get('/api/email/status'), get('/api/push/status')]).then(([email, push]) => {
      if (!alive) return;
      setHealth([
        {
          label: 'Email (codes and notices)',
          ok: !!email?.ok,
          detail: email?.ok ? 'Working' : String(email?.error ?? 'Not configured or not reachable'),
        },
        {
          label: 'Phone notifications',
          ok: !!push?.configured,
          detail: push?.configured ? (push.lastError ? `Configured · last error: ${String(push.lastError)}` : 'Configured') : 'Not configured',
        },
      ]);
    });
    return () => {
      alive = false;
    };
  }, []);

  return (
    <div className="space-y-6">
      <PageHeader title="Settings" subtitle="Your admin account and the state of the Kivora server." />

      <div className="grid grid-cols-1 gap-6 lg:grid-cols-2">
        <Card title="Your account">
          <div className="space-y-4 px-5 py-4 text-sm">
            <div>
              <div className="text-slate-500">Signed in as</div>
              <div className="font-medium text-slate-900">{me.name ? `${me.name} · ` : ''}{me.email}</div>
            </div>
            <button type="button" onClick={() => void signOut()} className="inline-flex items-center gap-2 rounded-xl border border-slate-300 px-4 py-2 font-medium text-slate-700 hover:bg-slate-50">
              <LogOut className="h-4 w-4" /> Sign out
            </button>
          </div>
        </Card>

        <Card title="Server">
          <ul className="divide-y divide-slate-100 text-sm">
            {health.map((h) => (
              <li key={h.label} className="flex items-start gap-3 px-5 py-3">
                {h.ok === null ? <span className="mt-1 h-3 w-3 rounded-full bg-slate-300" /> : h.ok ? <CheckCircle2 className="h-4 w-4 text-emerald-600" /> : <XCircle className="h-4 w-4 text-red-600" />}
                <div>
                  <div className="font-medium text-slate-900">{h.label}</div>
                  <div className="text-xs text-slate-500">{h.detail}</div>
                </div>
              </li>
            ))}
          </ul>
        </Card>

        <Card title="Who can use the web admin" className="lg:col-span-2">
          <div className="space-y-3 px-5 py-4 text-sm">
            <ul className="flex flex-wrap gap-2">
              {me.admins.map((e) => (
                <li key={e} className="rounded-full bg-slate-100 px-3 py-1 font-mono text-xs text-slate-700">{e}</li>
              ))}
            </ul>
            <p className="text-xs text-slate-500">
              Access is controlled on the server by <code className="rounded bg-slate-100 px-1">KIVORA_ADMIN_EMAILS</code> (comma separated). To add or remove an
              administrator, change it in the hosting settings (Render → Environment) and redeploy. Each address must belong to a Kivora account with a verified
              email.
            </p>
          </div>
        </Card>
      </div>
    </div>
  );
}
