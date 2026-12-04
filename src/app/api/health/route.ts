import { NextResponse } from 'next/server';
import { sql } from 'drizzle-orm';
import { db } from '@/lib/db';

/**
 * Liveness and readiness for the container's HEALTHCHECK.
 *
 * Deliberately separate from /api/auth/check: that endpoint sits behind a
 * shared, global rate limit (it is a brute-force surface), so anyone hammering
 * it could exhaust the bucket, turn the health probe into a 429, and get the
 * container marked unhealthy and restarted. This route is exempt from rate
 * limiting and authentication in the middleware, reveals nothing, and checks
 * the one dependency that matters: the database.
 */
export const dynamic = 'force-dynamic';

export async function GET() {
  try {
    await db.execute(sql`SELECT 1`);
    return NextResponse.json({ status: 'ok' }, { headers: { 'Cache-Control': 'no-store' } });
  } catch (error) {
    console.error('Health check failed:', error);
    return NextResponse.json({ status: 'unavailable' }, { status: 503, headers: { 'Cache-Control': 'no-store' } });
  }
}
