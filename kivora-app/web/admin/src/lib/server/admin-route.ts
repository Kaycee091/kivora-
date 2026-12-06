import { NextResponse } from 'next/server';
import { z } from 'zod';
import { requireAdmin } from './admin';
import { ApiError, handleError } from './http';

/** Wraps an admin GET handler: checks the caller is a web admin, never caches. */
export function adminGet<P = Record<string, never>>(
  handler: (request: Request, params: P) => Promise<Record<string, unknown>>,
) {
  return async (request: Request, ctx: { params: Promise<P> }) => {
    try {
      await requireAdmin(request);
      const body = await handler(request, (await ctx?.params) ?? ({} as P));
      return NextResponse.json(body, { headers: { 'Cache-Control': 'no-store' } });
    } catch (error) {
      const res = handleError(request, error);
      res.headers.set('Cache-Control', 'no-store');
      return res;
    }
  };
}

export function uuidParam(value: string, what: string): string {
  if (!z.string().uuid().safeParse(value).success) throw new ApiError(404, `${what} not found.`);
  return value;
}

export function intParam(url: URL, name: string, fallback: number): number {
  const n = Number.parseInt(url.searchParams.get(name) ?? '', 10);
  return Number.isFinite(n) && n > 0 ? n : fallback;
}
