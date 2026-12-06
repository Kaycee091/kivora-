'use client';

import React, { createContext, useCallback, useContext, useEffect, useState } from 'react';
import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { Building2, Inbox, LayoutDashboard, Loader2, LogOut, Menu, Settings, ShieldAlert, Users, X } from 'lucide-react';
import { cn } from '@/lib/utils';
import { supabase, supabaseConfigured } from '@/lib/supabase/client';
import { adminFetch, AdminApiError, type MeData } from '@/lib/admin/api';

const NAV = [
  { name: 'Dashboard', href: '/', icon: LayoutDashboard },
  { name: 'Users', href: '/users', icon: Users },
  { name: 'Branches', href: '/branches', icon: Building2 },
  { name: 'Membership requests', href: '/requests', icon: Inbox },
  { name: 'Settings', href: '/settings', icon: Settings },
];

const MeContext = createContext<{ me: MeData; signOut: () => Promise<void> } | null>(null);

export function useMe() {
  const ctx = useContext(MeContext);
  if (!ctx) throw new Error('useMe outside AdminShell');
  return ctx;
}

type Gate =
  | { state: 'checking' }
  | { state: 'signed_out'; message?: string }
  | { state: 'admin'; me: MeData };

export function AdminShell({ children }: { children: React.ReactNode }) {
  const [queryClient] = useState(() => new QueryClient({ defaultOptions: { queries: { staleTime: 5_000 } } }));
  const [gate, setGate] = useState<Gate>({ state: 'checking' });

  const check = useCallback(async () => {
    const { data } = await supabase.auth.getSession();
    if (!data.session) {
      setGate({ state: 'signed_out' });
      return;
    }
    try {
      setGate({ state: 'admin', me: await adminFetch<MeData>('/api/admin/me') });
    } catch (e) {
      const err = e as AdminApiError;
      if (err.status === 403 || err.status === 401) {
        // Not an administrator: do not keep the session in this browser.
        await supabase.auth.signOut();
        setGate({ state: 'signed_out', message: err.message });
      } else {
        setGate({ state: 'signed_out', message: err.message });
      }
    }
  }, []);

  useEffect(() => {
    void check();
    const { data } = supabase.auth.onAuthStateChange((event) => {
      if (event === 'SIGNED_OUT') {
        queryClient.clear();
        setGate((g) => (g.state === 'signed_out' ? g : { state: 'signed_out' }));
      }
    });
    return () => data.subscription.unsubscribe();
  }, [check, queryClient]);

  const signOut = useCallback(async () => {
    await supabase.auth.signOut();
    queryClient.clear();
    setGate({ state: 'signed_out' });
  }, [queryClient]);

  if (gate.state === 'checking') {
    return (
      <div className="flex min-h-screen items-center justify-center text-sm text-slate-500">
        <Loader2 className="mr-2 h-4 w-4 animate-spin" /> Checking your session…
      </div>
    );
  }
  if (gate.state === 'signed_out') return <SignIn message={gate.message} onSignedIn={check} />;

  return (
    <QueryClientProvider client={queryClient}>
      <MeContext.Provider value={{ me: gate.me, signOut }}>
        <Frame me={gate.me} signOut={signOut}>
          {children}
        </Frame>
      </MeContext.Provider>
    </QueryClientProvider>
  );
}

function Frame({ me, signOut, children }: { me: MeData; signOut: () => Promise<void>; children: React.ReactNode }) {
  const pathname = usePathname();
  const [open, setOpen] = useState(false);
  useEffect(() => setOpen(false), [pathname]);

  const active = (href: string) => (href === '/' ? pathname === '/' : pathname === href || pathname.startsWith(`${href}/`));

  const nav = (
    <nav className="flex-1 space-y-1 px-3 py-4" aria-label="Main">
      {NAV.map(({ name, href, icon: Icon }) => (
        <Link
          key={href}
          href={href}
          aria-current={active(href) ? 'page' : undefined}
          className={cn(
            'flex items-center gap-3 rounded-xl px-3 py-2.5 text-sm font-medium transition-colors',
            active(href) ? 'bg-teal-600 text-white' : 'text-slate-300 hover:bg-slate-800 hover:text-white',
          )}
        >
          <Icon className="h-4 w-4" />
          {name}
        </Link>
      ))}
    </nav>
  );

  const account = (
    <div className="border-t border-slate-800 p-4">
      <div className="truncate text-xs text-slate-400" title={me.email}>{me.email}</div>
      <button type="button" onClick={() => void signOut()} className="mt-2 inline-flex items-center gap-2 text-sm font-medium text-slate-300 hover:text-white">
        <LogOut className="h-4 w-4" /> Sign out
      </button>
    </div>
  );

  const brand = (
    <div className="flex items-center gap-3">
      <div className="flex h-8 w-8 items-center justify-center rounded-lg bg-teal-500 text-lg font-extrabold text-white">K</div>
      <div>
        <span className="font-bold tracking-wide text-white">KIVORA</span>
        <span className="-mt-1 block text-[10px] font-medium uppercase tracking-widest text-teal-400">Web admin</span>
      </div>
    </div>
  );

  return (
    <div className="min-h-screen bg-slate-50">
      {/* Desktop sidebar */}
      <aside className="fixed inset-y-0 left-0 z-30 hidden w-60 flex-col bg-slate-900 lg:flex">
        <div className="flex h-16 items-center border-b border-slate-800 px-5">{brand}</div>
        {nav}
        {account}
      </aside>

      {/* Phone and tablet top bar */}
      <header className="sticky top-0 z-30 flex h-14 items-center justify-between bg-slate-900 px-4 lg:hidden">
        {brand}
        <button type="button" aria-label={open ? 'Close menu' : 'Open menu'} aria-expanded={open} onClick={() => setOpen((o) => !o)} className="rounded-lg p-2 text-slate-200 hover:bg-slate-800">
          {open ? <X className="h-5 w-5" /> : <Menu className="h-5 w-5" />}
        </button>
      </header>
      {open && (
        <div className="fixed inset-x-0 top-14 z-30 flex flex-col bg-slate-900 shadow-xl lg:hidden">
          {nav}
          {account}
        </div>
      )}

      <main className="px-4 py-6 sm:px-6 lg:ml-60 lg:px-10 lg:py-8">
        <div className="mx-auto max-w-6xl">{children}</div>
      </main>
    </div>
  );
}

function SignIn({ message, onSignedIn }: { message?: string; onSignedIn: () => Promise<void> }) {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(message ?? null);
  useEffect(() => setError(message ?? null), [message]);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    const { error: err } = await supabase.auth.signInWithPassword({ email: email.trim(), password });
    if (err) {
      setError(/invalid/i.test(err.message) ? 'Wrong email or password.' : err.message);
      setBusy(false);
      return;
    }
    setPassword('');
    await onSignedIn();
    setBusy(false);
  }

  return (
    <div className="flex min-h-screen items-center justify-center bg-slate-50 px-4">
      <form onSubmit={submit} className="w-full max-w-sm space-y-5 rounded-2xl border border-slate-200 bg-white p-7 shadow-sm">
        <div className="flex items-center gap-3">
          <div className="flex h-10 w-10 items-center justify-center rounded-xl bg-teal-600 text-xl font-extrabold text-white">K</div>
          <div>
            <h1 className="text-lg font-bold text-slate-900">Kivora web admin</h1>
            <p className="text-xs text-slate-500">For Kivora administrators only</p>
          </div>
        </div>

        {!supabaseConfigured && (
          <p className="rounded-xl bg-amber-50 px-3 py-2 text-sm text-amber-800">
            This site is missing NEXT_PUBLIC_SUPABASE_URL or NEXT_PUBLIC_SUPABASE_ANON_KEY. Set them on the server and rebuild.
          </p>
        )}
        {error && (
          <p className="flex items-start gap-2 rounded-xl bg-red-50 px-3 py-2 text-sm text-red-800" role="alert">
            <ShieldAlert className="mt-0.5 h-4 w-4 shrink-0" /> {error}
          </p>
        )}

        <label className="block text-sm">
          <span className="font-medium text-slate-700">Email</span>
          <input type="email" autoComplete="username" required value={email} onChange={(e) => setEmail(e.target.value)} className="mt-1 w-full rounded-xl border border-slate-300 px-3 py-2 focus:border-teal-500 focus:outline-none focus:ring-2 focus:ring-teal-500/30" />
        </label>
        <label className="block text-sm">
          <span className="font-medium text-slate-700">Password</span>
          <input type="password" autoComplete="current-password" required value={password} onChange={(e) => setPassword(e.target.value)} className="mt-1 w-full rounded-xl border border-slate-300 px-3 py-2 focus:border-teal-500 focus:outline-none focus:ring-2 focus:ring-teal-500/30" />
        </label>
        <button type="submit" disabled={busy || !supabaseConfigured} className="flex w-full items-center justify-center gap-2 rounded-xl bg-teal-600 px-4 py-2.5 text-sm font-semibold text-white hover:bg-teal-700 disabled:opacity-60">
          {busy && <Loader2 className="h-4 w-4 animate-spin" />} Sign in
        </button>
        <p className="text-xs text-slate-500">Use your Kivora account. Only accounts on the administrator list can open this site.</p>
      </form>
    </div>
  );
}
