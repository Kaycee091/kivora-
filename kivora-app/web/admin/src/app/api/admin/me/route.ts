import { NextResponse } from 'next/server';
import { adminEmails, requireAdmin } from '@/lib/server/admin';
import { handleError } from '@/lib/server/http';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

// Who is signed in to the web admin. 401 = not signed in, 403 = not an admin.
export async function GET(request: Request) {
  try {
    const user = await requireAdmin(request);
    return NextResponse.json(
      {
        email: user.email,
        name: (user.user_metadata?.full_name as string | undefined) ?? null,
        // Shown on the Settings page so admins know who else has access.
        admins: adminEmails(),
      },
      { headers: { 'Cache-Control': 'no-store' } },
    );
  } catch (error) {
    return handleError(request, error);
  }
}
