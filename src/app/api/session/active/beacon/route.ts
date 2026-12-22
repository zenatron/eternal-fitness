import { NextRequest, NextResponse } from 'next/server';
import { getUserId } from '@/lib/auth';
import { db } from '@/lib/db';
import { getActiveWorkout, isSameStart, putActiveWorkout } from '@/lib/workout/activeWorkout';
import { ActiveWorkoutSessionData } from '@/types/workout';
import { updateSessionSchema } from '@/lib/validation/activeSession';

/**
 * Last-gasp save target for `navigator.sendBeacon`.
 *
 * When the OS kills a backgrounded tab, an in-flight fetch dies with it —
 * sendBeacon is handed to the browser and completes after teardown, but it can
 * only issue a POST and cannot read the response. Hence a separate endpoint
 * rather than reusing PATCH.
 *
 * IndexedDB is still the real durability guarantee (see ActiveWorkoutProvider);
 * this just narrows the window where the server copy lags behind.
 */
export async function POST(request: NextRequest) {
  try {
    const userId = await getUserId();
    // Nothing can be reported to a caller that is already gone, so failures
    // here are silent by design — 204 regardless.
    if (!userId) return new NextResponse(null, { status: 204 });

    const body = await request.json().catch(() => null);
    if (!body) return new NextResponse(null, { status: 204 });

    const parsed = updateSessionSchema.safeParse(body);
    if (!parsed.success) return new NextResponse(null, { status: 204 });

    const { startedAt: about, ...updates } = parsed.data;

    const active = await getActiveWorkout(db, userId);
    if (!active) return new NextResponse(null, { status: 204 });
    if (about && !isSameStart(active.startedAt, new Date(about))) return new NextResponse(null, { status: 204 });

    const current = active.data;

    // Deliberately no version check: a beacon is a best-effort flush of work the
    // user already did, and rejecting it would throw that work away for the sake
    // of a conflict no one is around to resolve.
    const merged: ActiveWorkoutSessionData = {
      ...current,
      ...updates,
      lastPauseTime:
        updates.lastPauseTime === undefined
          ? current.lastPauseTime
          : updates.lastPauseTime === null
            ? undefined
            : new Date(updates.lastPauseTime),
      segmentStartedAt:
        updates.segmentStartedAt === undefined
          ? current.segmentStartedAt
          : updates.segmentStartedAt === null
            ? undefined
            : new Date(updates.segmentStartedAt),
      version: active.version + 1,
      lastUpdated: new Date(),
    };

    await putActiveWorkout(db, userId, active.templateId, merged, active.startedAt);

    return new NextResponse(null, { status: 204 });
  } catch (error) {
    console.error('Beacon save failed:', error);
    return new NextResponse(null, { status: 204 });
  }
}
