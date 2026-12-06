import { listRequests, REQUEST_FILTERS, type RequestFilter } from '@/lib/server/admin-data';
import { adminGet, intParam } from '@/lib/server/admin-route';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

export const GET = adminGet(async (request) => {
  const url = new URL(request.url);
  const raw = url.searchParams.get('status') ?? 'open';
  const status = (REQUEST_FILTERS as readonly string[]).includes(raw) ? (raw as RequestFilter) : 'open';
  return listRequests({ status, page: intParam(url, 'page', 1), pageSize: intParam(url, 'pageSize', 25) });
});
