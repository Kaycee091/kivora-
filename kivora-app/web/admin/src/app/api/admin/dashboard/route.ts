import { loadDashboard } from '@/lib/server/admin-data';
import { adminGet } from '@/lib/server/admin-route';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

export const GET = adminGet(async () => loadDashboard());
