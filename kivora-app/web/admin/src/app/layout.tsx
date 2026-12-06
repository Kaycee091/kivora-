import React from 'react';
import type { Metadata, Viewport } from 'next';
import '@/styles/globals.css';
import { AdminShell } from '@/components/admin/shell';

export const metadata: Metadata = {
  title: 'Kivora Web Admin',
  description: 'Kivora users, branches and membership requests.',
  robots: { index: false, follow: false },
};

export const viewport: Viewport = { width: 'device-width', initialScale: 1 };

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body className="bg-slate-50 text-slate-900 antialiased">
        <AdminShell>{children}</AdminShell>
      </body>
    </html>
  );
}
