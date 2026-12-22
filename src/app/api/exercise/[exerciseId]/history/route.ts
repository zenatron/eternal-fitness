import {NextRequest} from 'next/server';
import { getUserId } from '@/lib/auth';
import { db } from '@/lib/db';
import { setEntries, userStats } from '@/lib/db/schema';
import { and, asc, desc, eq } from 'drizzle-orm';
import type { UserPersonalRecords, ExercisePR } from '@/types/personalRecords';
import { canonicalExerciseKey, exerciseDisplayName } from '@/lib/exerciseLookup';
import { exerciseLookupFor } from '@/lib/userExerciseLookup';
import { bestOneRepMax } from '@/utils/oneRepMax';
import { errorResponse, successResponse } from '@/lib/api/response';

/**
 * Full history for one exercise.
 *
 * The sibling `last-performance` route answers "what did I do last time" for
 * many exercises at once. This answers "how has this lift moved over time" for
 * one — the question a training log exists to answer, and the one the app had
 * no way to ask.
 *
 * GET /api/exercise/:exerciseId/history?limit=200
 */

/** Sessions returned: about a year for someone training four times a week. */
const DEFAULT_LIMIT = 200;
const MAX_LIMIT = 500;

export interface ExerciseHistoryPoint {
  sessionId: string;
  performedAt: string;
  /** Best estimated 1RM in the session; null for cardio and high-rep work. */
  oneRepMax: number | null;
  /** The set the estimate came from, so the number is attributable. */
  bestSet: { weight: number; reps: number } | null;
  heaviest: number;
  volume: number;
  sets: number;
  totalReps: number;
  duration: number;
  distance: number;
}

export async function GET(
  request: NextRequest,
  { params }: { params: Promise<{ exerciseId: string }> }
) {
  try {
    const userId = await getUserId();
    if (!userId) return errorResponse('Unauthorized', 401);

    const { exerciseId } = await params;
    // Callers arrive with slugs, display names and raw keys; normalise so all
    // three resolve to the same history.
    const key = canonicalExerciseKey(decodeURIComponent(exerciseId));

    const requested = Number.parseInt(request.nextUrl.searchParams.get('limit') ?? '', 10);
    const limit = Number.isFinite(requested)
      ? Math.min(Math.max(requested, 1), MAX_LIMIT)
      : DEFAULT_LIMIT;

    const [rows, stats] = await Promise.all([
      // Indexed on (user, exercise, date), so this no longer scans a bounded
      // window of whole sessions and misses anything older. Sets per session
      // are few; the row cap only guards a pathological history.
      db
        .select({
          sessionId: setEntries.sessionId,
          performedAt: setEntries.performedAt,
          reps: setEntries.reps,
          weight: setEntries.weight,
          durationSeconds: setEntries.durationSeconds,
          distance: setEntries.distance,
          volume: setEntries.volume,
        })
        .from(setEntries)
        .where(and(eq(setEntries.userId, userId), eq(setEntries.exerciseKey, key)))
        .orderBy(desc(setEntries.performedAt), asc(setEntries.exerciseIndex), asc(setEntries.setIndex))
        .limit(limit * 40),
      db
        .select({ personalRecords: userStats.personalRecords })
        .from(userStats)
        .where(eq(userStats.userId, userId)),
    ]);

    // Newest first, one point per session, up to `limit` sessions.
    const bySession = new Map<string, typeof rows>();
    for (const row of rows) {
      const list = bySession.get(row.sessionId);
      if (list) list.push(row);
      else if (bySession.size < limit) bySession.set(row.sessionId, [row]);
    }

    const history: ExerciseHistoryPoint[] = [];
    for (const [sessionId, sets] of bySession) {
      const best = bestOneRepMax(sets.map(s => ({
        completed: true, skipped: false,
        actualWeight: s.weight ?? undefined, actualReps: s.reps ?? undefined,
      })));
      history.push({
        sessionId,
        performedAt: sets[0].performedAt.toISOString(),
        oneRepMax: best?.oneRepMax ?? null,
        bestSet: best ? { weight: best.weight, reps: best.reps } : null,
        heaviest: sets.reduce((m, s) => Math.max(m, s.weight ?? 0), 0),
        volume: sets.reduce((t, s) => t + s.volume, 0),
        sets: sets.length,
        totalReps: sets.reduce((t, s) => t + (s.reps ?? 0), 0),
        duration: sets.reduce((t, s) => t + (s.durationSeconds ?? 0), 0),
        distance: sets.reduce((t, s) => t + (s.distance ?? 0), 0),
      });
    }
    const truncated = bySession.size === limit && rows.length > history.reduce((t, h) => t + h.sets, 0);

    // Oldest first: every consumer is a chart, and charts read left to right.
    history.reverse();

    const records: UserPersonalRecords = (stats[0]?.personalRecords as UserPersonalRecords) ?? {};
    const displayName = exerciseDisplayName(key);
    // PRs are keyed by display name, which is what the write path stores.
    const exercisePR: ExercisePR = records[displayName] ?? records[key] ?? {};
    const meta = (await exerciseLookupFor(userId))(key);

    return successResponse({
      exerciseKey: key,
      name: displayName,
      muscles: meta?.muscles ?? [],
      equipment: meta?.equipment ?? [],
      exerciseType: meta?.exerciseType ?? 'strength',
      personalRecords: exercisePR,
      history,
      // The scan is bounded, so say so rather than implying this is everything.
      truncated,
    });
  } catch (error) {
    console.error('Failed to load exercise history:', error);
    return errorResponse('Failed to load exercise history', 500);
  }
}
