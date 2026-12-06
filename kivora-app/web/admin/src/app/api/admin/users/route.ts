import { listUsers } from '@/lib/server/admin-data';
import { adminGet, intParam } from '@/lib/server/admin-route';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

export const GET = adminGet(async (request) => {
  const url = new URL(request.url);
  return listUsers({ q: url.searchParams.get('q') ?? '', page: intParam(url, 'page', 1), pageSize: intParam(url, 'pageSize', 25) });
});
