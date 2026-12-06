import { branchDetail } from '@/lib/server/admin-data';
import { adminGet, uuidParam } from '@/lib/server/admin-route';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

export const GET = adminGet<{ id: string }>(async (_request, { id }) => branchDetail(uuidParam(id, 'Branch')));
