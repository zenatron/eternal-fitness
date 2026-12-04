import {NextRequest} from 'next/server';
import { getUserId } from '@/lib/auth';
import { db } from '@/lib/db';
import { setEntries } from '@/lib/db/schema';
import { and, asc, eq, inArray, sql } from 'drizzle-orm';
import { canonicalExerciseKey } from '@/lib/exerciseLookup';
import { errorResponse, successResponse } from '@/lib/api/response';

/**
 * What the user did last time, per exercise.
 *
 * Progressive overload is the whole point of a training log, and it is
 * impossible to apply if you cannot remember what you lifted last week. This
 * feeds the "last time" reference shown against each set, and the prefill for
 * a fresh workout.
 *
 * GET /api/exercise/last-performance?keys=Bench%20Press,Squat
 */

export interface LastPerformance {
  exerciseKey: string;
  performedAt: string;
  sets: {
    reps?: number;
    weight?: number;
    duration?: number;
    distance?: number;
    rpe?: number;
  }[];
  bestWeight?: number;
  totalVolume: number;
}

export async function GET(request: NextRequest) {
  try {
    const userId = await getUserId();
    if (!userId) return errorResponse('Unauthorized', 401);

    const keysParam = request.nextUrl.searchParams.get('keys');
    if (!keysParam) return successResponse({ performances: {} });

    // Normalise up front so slug-keyed and display-name-keyed callers agree.
    const requestedKeys = keysParam
      .split(',')
      .map((key) => key.trim())
      .filter(Boolean)
      .map(canonicalExerciseKey);

    if (requestedKeys.length === 0) return successResponse({ performances: {} });

    const wanted = new Set(requestedKeys);

    // The most recent session per exercise, straight from the set rows: an
    // exercise last trained two months and forty sessions ago still has a
    // "last time", which the old 30-session scan of the JSON missed.
    const rows = await db
      .select({
        exerciseKey: setEntries.exerciseKey,
        sessionId: setEntries.sessionId,
        performedAt: setEntries.performedAt,
        reps: setEntries.reps,
        weight: setEntries.weight,
        durationSeconds: setEntries.durationSeconds,
        distance: setEntries.distance,
        rpe: setEntries.rpe,
        volume: setEntries.volume,
      })
      .from(setEntries)
      .where(and(
        eq(setEntries.userId, userId),
        inArray(setEntries.exerciseKey, [...wanted]),
        sql`${setEntries.sessionId} = (
          SELECT s2.session_id FROM set_entries s2
          WHERE s2.user_id = ${setEntries.userId} AND s2.exercise_key = ${setEntries.exerciseKey}
          ORDER BY s2.performed_at DESC LIMIT 1
        )`,
      ))
      .orderBy(asc(setEntries.exerciseIndex), asc(setEntries.setIndex));

    const performances: Record<string, LastPerformance> = {};
    for (const row of rows) {
      const p = (performances[row.exerciseKey] ??= {
        exerciseKey: row.exerciseKey,
        performedAt: row.performedAt.toISOString(),
        sets: [],
        bestWeight: 0,
        totalVolume: 0,
      });
      p.sets.push({
        reps: row.reps ?? undefined,
        weight: row.weight ?? undefined,
        duration: row.durationSeconds ?? undefined,
        distance: row.distance ?? undefined,
        rpe: row.rpe ?? undefined,
      });
      p.bestWeight = Math.max(p.bestWeight ?? 0, row.weight ?? 0);
      p.totalVolume += row.volume;
    }

    return successResponse({ performances });
  } catch (error) {
    console.error('Failed to load last performance:', error);
    return errorResponse('Failed to load previous performance', 500);
  }
}
