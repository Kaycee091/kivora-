import { json, preflight } from '@/lib/server/http';
import { pushStatus } from '@/lib/server/push';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

export const OPTIONS = preflight;

// Health check for phone push: whether Firebase is configured and how sending is going.
// Never returns keys or tokens.
export async function GET(request: Request) {
  return json(request, { ok: true, ...pushStatus() });
}
