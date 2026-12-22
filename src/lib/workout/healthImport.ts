import { resolveExercise } from '@/lib/exerciseLookup';
import { and, eq, inArray, isNotNull } from 'drizzle-orm';
import { cleanHealthMetrics, healthMetricsSchema } from '@/lib/workout/healthMetrics';
import { z } from 'zod';
import { workoutSessions } from '@/lib/db/schema';
import type { db as Db } from '@/lib/db';
import { exercises as library } from '@/lib/exercises';
import { createWorkoutTemplate } from '@/utils/workoutJsonUtils';
import { recomputePerformanceVolume } from '@/lib/volume';
import { getUserTimeZone } from '@/lib/userTimeZone';
import { computeStreakFromHistory, getStreakBaseline, recordWorkoutCompletion } from '@/lib/workout/completion';
import { grantCompletionRewards } from '@/lib/workout/rewards';
import { WorkoutType, Difficulty, type ExercisePerformance } from '@/types/workout';

/**
 * Cardio the Watch recorded, added as Eternal sessions.
 *
 * A session, not a side table: distance, hours, the forge, records and
 * history already understand a cardio session, so an imported run counts
 * everywhere a logged one does without each of them learning about Health.
 * The Health workout id is stored on the session, and the unique index on it
 * means a run is imported once however many phones or retries send it.
 */

export const HEALTH_ACTIVITIES = [
  'running', 'walking', 'hiking', 'cycling', 'swimming', 'rowing',
  'elliptical', 'stairs', 'jumpRope', 'hiit', 'mixedCardio',
] as const;

export const healthWorkoutSchema = z.object({
  workoutId: z.string().min(1).max(64),
  activity: z.enum(HEALTH_ACTIVITIES),
  indoor: z.boolean().optional(),
  /** What to call the session, e.g. "Outdoor Run". */
  name: z.string().min(1).max(120),
  start: z.string().datetime({ offset: true }),
  end: z.string().datetime({ offset: true }),
  /** Seconds moving; pauses excluded. */
  duration: z.number().positive().max(86400),
  /** Metres. */
  distance: z.number().nonnegative().max(1_000_000).nullable().optional(),
  source: z.string().max(120).optional(),
  activeCalories: z.number().nonnegative().max(20000).nullable().optional(),
  avgHeartRate: z.number().positive().max(260).nullable().optional(),
  maxHeartRate: z.number().positive().max(260).nullable().optional(),
  metrics: healthMetricsSchema.nullable().optional(),
});

export type HealthWorkout = z.infer<typeof healthWorkoutSchema>;

export type HealthImportResult =
  | { workoutId: string; status: 'imported'; sessionId: string }
  | { workoutId: string; status: 'exists'; sessionId: string }
  | { workoutId: string; status: 'invalid' };

/** The library exercise each kind of Watch workout becomes. */
export function exerciseFor(w: Pick<HealthWorkout, 'activity' | 'indoor'>): string & keyof typeof library {
  switch (w.activity) {
    case 'running': return w.indoor ? 'Treadmill Running' : 'Outdoor Running';
    case 'cycling': return w.indoor ? 'Stationary Bike' : 'Outdoor Cycling';
    case 'walking': return 'Walking';
    case 'hiking': return 'Hiking';
    case 'swimming': return 'Swimming';
    case 'rowing': return 'Rowing Machine';
    case 'elliptical': return 'Elliptical';
    case 'stairs': return 'Stair Climber';
    case 'jumpRope': return 'Jump Rope';
    case 'hiit': return 'HIIT';
    case 'mixedCardio': return 'Mixed Cardio';
  }
}

export async function importHealthWorkouts(
  database: typeof Db,
  userId: string,
  workouts: HealthWorkout[],
): Promise<HealthImportResult[]> {
  const ids = [...new Set(workouts.map(w => w.workoutId))];
  const existing = ids.length === 0 ? [] : await database
    .select({ id: workoutSessions.id, workoutId: workoutSessions.healthWorkoutId })
    .from(workoutSessions)
    .where(and(eq(workoutSessions.userId, userId), isNotNull(workoutSessions.healthWorkoutId),
      inArray(workoutSessions.healthWorkoutId, ids)));
  const held = new Map(existing.map(e => [e.workoutId!, e.id]));

  const results: HealthImportResult[] = [];
  // Oldest first, so records are earned in the order they happened.
  const ordered = [...workouts].sort((a, b) => a.end.localeCompare(b.end));
  for (const w of ordered) {
    const prior = held.get(w.workoutId);
    if (prior) { results.push({ workoutId: w.workoutId, status: 'exists', sessionId: prior }); continue; }
    const end = new Date(w.end);
    if (Number.isNaN(end.getTime()) || end.getTime() > Date.now() + 5 * 60_000) {
      results.push({ workoutId: w.workoutId, status: 'invalid' });
      continue;
    }
    const sessionId = await importOne(database, userId, w, end);
    held.set(w.workoutId, sessionId);
    results.push({ workoutId: w.workoutId, status: 'imported', sessionId });
  }
  return results;
}

async function importOne(database: typeof Db, userId: string, w: HealthWorkout, completedAt: Date): Promise<string> {
  const key = exerciseFor(w) as string & keyof typeof library;
  const meta = library[key];
  const duration = Math.round(w.duration);
  const distance = w.distance && w.distance > 0 ? w.distance : undefined;
  const template = createWorkoutTemplate(
    w.name,
    [{ exerciseKey: key, name: meta.name, muscles: [...meta.muscles], equipment: [...meta.equipment],
       sets: [{ reps: 0, duration, distance }] }],
    { workoutType: WorkoutType.CARDIO, difficulty: Difficulty.INTERMEDIATE },
  );
  const exercise = template.exercises[0];
  const performance: { [id: string]: ExercisePerformance } = {
    [exercise.id]: {
      exerciseKey: key,
      sets: [{ setId: exercise.sets[0].id, actualReps: 0, actualDuration: duration, actualDistance: distance, completed: true }],
      totalVolume: 0,
    },
  };
  const recomputed = recomputePerformanceVolume(performance, template, { library: resolveExercise });

  return database.transaction(async (tx) => {
    const [session] = await tx.insert(workoutSessions).values({
      userId,
      completedAt,
      duration,
      notes: null,
      totalVolume: recomputed.totalVolume,
      totalSets: recomputed.completedSets,
      totalExercises: recomputed.totalExercises,
      personalRecords: 0,
      performanceData: {
        templateSnapshot: template,
        performance: recomputed.performance,
        metrics: {
          totalVolume: recomputed.totalVolume, totalSets: recomputed.totalSets,
          totalExercises: recomputed.totalExercises, completedSets: recomputed.completedSets,
          skippedSets: 0, personalRecords: [], volumeRecords: [], adherenceScore: 100,
        },
        environment: {},
      } as never,
      healthWorkoutId: w.workoutId,
      healthSource: w.source ?? null,
      activeCalories: w.activeCalories ?? null,
      avgHeartRate: w.avgHeartRate ?? null,
      maxHeartRate: w.maxHeartRate ?? null,
      healthMetrics: cleanHealthMetrics(w.metrics),
    }).returning({ id: workoutSessions.id });

    // From full history: an old run can bridge two lit stretches.
    const timeZone = await getUserTimeZone(userId, tx);
    const streak = await computeStreakFromHistory(tx, userId, timeZone, await getStreakBaseline(tx, userId));
    await recordWorkoutCompletion(tx, {
      userId, timeZone, streak, completionTime: completedAt, durationSeconds: duration,
      totals: { totalVolume: recomputed.totalVolume, totalSets: recomputed.completedSets, totalExercises: recomputed.totalExercises },
    });
    await grantCompletionRewards(tx, {
      userId, sessionId: session.id, performance: recomputed.performance, template,
      completedAt, completedSets: recomputed.completedSets,
    });
    return session.id;
  });
}
