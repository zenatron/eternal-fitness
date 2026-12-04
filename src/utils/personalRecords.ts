import { UserPersonalRecords, PRUpdate, PRType } from '@/types/personalRecords';
import { PerformedSet, ExercisePerformance, WorkoutSessionData } from '@/types/workout';
import { db } from '@/lib/db';
import { userStats, workoutSessions } from '@/lib/db/schema';
import { and, asc, eq, isNotNull, sql } from 'drizzle-orm';
import type { Tx } from '@/lib/workout/completion';
import { formatPRValue } from '@/utils/prFormatting';
import { bestOneRepMax } from '@/utils/oneRepMax';
import { volumeMultiplier } from '@/lib/volume';

export function detectPersonalRecords(
  exerciseName: string,
  performedSets: PerformedSet[],
  currentPRs: UserPersonalRecords,
  sessionId: string,
  perSide?: boolean,
): PRUpdate[] {
  const newPRs: PRUpdate[] = [];
  const exercisePR = currentPRs[exerciseName];

  const completedSets = performedSets.filter(set => set.completed);
  if (completedSets.length === 0) return newPRs;

  const strengthSets = completedSets.filter(set => set.actualWeight && set.actualReps);
  const cardioSets = completedSets.filter(set => set.actualDuration || set.actualDistance);

  // Strength PRs
  if (strengthSets.length > 0) {
    const maxWeightSet = strengthSets.reduce((max, set) =>
      (set.actualWeight || 0) > (max.actualWeight || 0) ? set : max,
    );

    const maxWeight = maxWeightSet.actualWeight || 0;
    const repsAtMaxWeight = maxWeightSet.actualReps || 0;

    const currentMaxWeight = exercisePR?.maxWeight?.value || 0;
    if (maxWeight > currentMaxWeight) {
      newPRs.push({ exerciseName, type: 'maxWeight', value: maxWeight, reps: repsAtMaxWeight, sessionId, baseline: currentMaxWeight <= 0 });
    }

    // Apply the per-side (dumbbell/unilateral) multiplier so volume PRs match
    // the session volume the user sees elsewhere (lib/volume).
    const rawVolume = strengthSets.reduce((total, set) => total + ((set.actualWeight || 0) * (set.actualReps || 0)), 0);
    const totalReps = strengthSets.reduce((total, set) => total + (set.actualReps || 0), 0);
    const totalVolume = rawVolume * volumeMultiplier(perSide);
    const avgWeight = totalReps > 0 ? rawVolume / totalReps : 0;

    const currentMaxVolume = exercisePR?.maxVolume?.value || 0;
    if (totalVolume > currentMaxVolume) {
      newPRs.push({ exerciseName, type: 'maxVolume', value: totalVolume, sets: strengthSets.length, avgWeight, sessionId, baseline: currentMaxVolume <= 0 });
    }

    /*
     * Estimated 1RM. Independent of the maxWeight record above: a set can beat
     * your best estimate without touching your heaviest single, which is
     * exactly the progress a max-weight-only log misses.
     *
     * bestOneRepMax returns null for high-rep work, where the formulas stop
     * being predictive - no record is claimed in that case rather than a
     * flattering one.
     */
    const best = bestOneRepMax(strengthSets);
    const currentMaxE1RM = exercisePR?.maxOneRepMax?.value || 0;
    if (best && best.oneRepMax > currentMaxE1RM) {
      newPRs.push({
        exerciseName,
        type: 'maxOneRepMax',
        value: best.oneRepMax,
        weight: best.weight,
        reps: best.reps,
        sessionId,
        baseline: currentMaxE1RM <= 0,
      });
    }
  }

  // Cardio PRs
  if (cardioSets.length > 0) {
    const totalDuration = cardioSets.reduce((total, set) => total + (set.actualDuration || 0), 0);
    const currentMaxDuration = exercisePR?.maxDuration?.value || 0;
    if (totalDuration > currentMaxDuration) {
      newPRs.push({ exerciseName, type: 'maxDuration', value: totalDuration, sessionId, baseline: currentMaxDuration <= 0 });
    }

    const totalDistance = cardioSets.reduce((total, set) => total + (set.actualDistance || 0), 0);
    const currentMaxDistance = exercisePR?.maxDistance?.value || 0;
    if (totalDistance > currentMaxDistance) {
      newPRs.push({ exerciseName, type: 'maxDistance', value: totalDistance, sessionId, baseline: currentMaxDistance <= 0 });
    }
  }

  return newPRs;
}

/**
 * `achievedAt` is when the session happened, not when it was saved: a workout
 * logged after the fact used to date its records to the moment of logging.
 */
export function updatePersonalRecords(
  currentPRs: UserPersonalRecords,
  newPRs: PRUpdate[],
  achievedAt: Date = new Date(),
): UserPersonalRecords {
  const updatedPRs = { ...currentPRs };
  const now = achievedAt.toISOString();

  newPRs.forEach(pr => {
    updatedPRs[pr.exerciseName] = { ...(updatedPRs[pr.exerciseName] ?? {}) };

    if (pr.type === 'maxOneRepMax') {
      updatedPRs[pr.exerciseName].maxOneRepMax = {
        value: pr.value,
        weight: pr.weight ?? pr.value,
        reps: pr.reps ?? 1,
        achievedAt: now,
        sessionId: pr.sessionId,
      };
    } else if (pr.type === 'maxWeight') {
      updatedPRs[pr.exerciseName].maxWeight = {
        value: pr.value,
        reps: pr.reps || 1,
        achievedAt: now,
        sessionId: pr.sessionId,
      };
    } else if (pr.type === 'maxVolume') {
      updatedPRs[pr.exerciseName].maxVolume = {
        value: pr.value,
        achievedAt: now,
        sessionId: pr.sessionId,
        sets: pr.sets || 1,
        avgWeight: pr.avgWeight || pr.value,
      };
    } else if (pr.type === 'maxDuration') {
      updatedPRs[pr.exerciseName].maxDuration = {
        value: pr.value,
        achievedAt: now,
        sessionId: pr.sessionId,
      };
    } else if (pr.type === 'maxDistance') {
      updatedPRs[pr.exerciseName].maxDistance = {
        value: pr.value,
        achievedAt: now,
        sessionId: pr.sessionId,
      };
    }
  });

  return updatedPRs;
}

export interface TopPR {
  exerciseName: string;
  type: PRType;
  value: number;
  achievedAt: string;
  reps?: number;
  sets?: number;
  weight?: number;
}

export function getTopPRs(
  personalRecords: UserPersonalRecords,
  limit: number = 10,
): Array<TopPR> {
  const allPRs: TopPR[] = [];

  Object.entries(personalRecords).forEach(([exerciseName, exercisePR]) => {
    if (exercisePR.maxOneRepMax) {
      allPRs.push({
        exerciseName, type: 'maxOneRepMax', value: exercisePR.maxOneRepMax.value,
        achievedAt: exercisePR.maxOneRepMax.achievedAt, reps: exercisePR.maxOneRepMax.reps,
        weight: exercisePR.maxOneRepMax.weight,
      });
    }
    if (exercisePR.maxWeight) {
      allPRs.push({
        exerciseName, type: 'maxWeight', value: exercisePR.maxWeight.value,
        achievedAt: exercisePR.maxWeight.achievedAt, reps: exercisePR.maxWeight.reps,
      });
    }
    if (exercisePR.maxVolume) {
      allPRs.push({
        exerciseName, type: 'maxVolume', value: exercisePR.maxVolume.value,
        achievedAt: exercisePR.maxVolume.achievedAt, sets: exercisePR.maxVolume.sets,
      });
    }
    if (exercisePR.maxDuration) {
      allPRs.push({
        exerciseName, type: 'maxDuration', value: exercisePR.maxDuration.value,
        achievedAt: exercisePR.maxDuration.achievedAt,
      });
    }
    if (exercisePR.maxDistance) {
      allPRs.push({
        exerciseName, type: 'maxDistance', value: exercisePR.maxDistance.value,
        achievedAt: exercisePR.maxDistance.achievedAt,
      });
    }
  });

  return allPRs.sort((a, b) => new Date(b.achievedAt).getTime() - new Date(a.achievedAt).getTime()).slice(0, limit);
}

export { formatPRValue };

export async function getUserPRs(userId: string): Promise<UserPersonalRecords> {
  const [stats] = await db
    .select({ personalRecords: userStats.personalRecords })
    .from(userStats)
    .where(eq(userStats.userId, userId));

  return (stats?.personalRecords as UserPersonalRecords) || {};
}

export function detectSessionPRs(
  performanceData: { [exerciseId: string]: ExercisePerformance },
  templateData: WorkoutSessionData['templateSnapshot'],
  currentPRs: UserPersonalRecords,
  sessionId: string,
): PRUpdate[] {
  const allNewPRs: PRUpdate[] = [];

  Object.entries(performanceData).forEach(([exerciseId, exercisePerformance]) => {
    const exerciseFromTemplate = templateData.exercises.find(ex => ex.exerciseKey === exercisePerformance.exerciseKey);
    const exerciseName = exerciseFromTemplate?.name || exercisePerformance.exerciseKey || exerciseId;
    const newPRs = detectPersonalRecords(exerciseName, exercisePerformance.sets, currentPRs, sessionId, exerciseFromTemplate?.perSide);
    allNewPRs.push(...newPRs);
  });

  return allNewPRs;
}

/**
 * Detects and persists PRs for a finished session.
 *
 * `tx` must be passed by callers that are inside a transaction. Several
 * completion routes call this from within `db.transaction(...)`, and it used to
 * issue its read and write on the pool *outside* that transaction — the PR
 * write survived a rollback of the surrounding work, and could interleave with
 * a concurrent completion's read-modify-write.
 */
export async function processWorkoutSessionPRs(
  userId: string,
  sessionId: string,
  performanceData: { [exerciseId: string]: ExercisePerformance },
  templateData: WorkoutSessionData['templateSnapshot'],
  tx?: Tx,
  achievedAt?: Date,
): Promise<{ newPRs: PRUpdate[]; updatedUserPRs: UserPersonalRecords }> {
  const executor = tx ?? db;

  const [statsRow] = await executor
    .select({ personalRecords: userStats.personalRecords })
    .from(userStats)
    .where(eq(userStats.userId, userId));
  const currentPRs = (statsRow?.personalRecords as UserPersonalRecords) || {};

  const newPRs = detectSessionPRs(performanceData, templateData, currentPRs, sessionId);
  const updatedPRs = updatePersonalRecords(currentPRs, newPRs, achievedAt);

  await executor
    .insert(userStats)
    .values({ userId, personalRecords: updatedPRs })
    .onConflictDoUpdate({
      target: userStats.userId,
      set: { personalRecords: updatedPRs },
    });

  return { newPRs, updatedUserPRs: updatedPRs };
}

/**
 * Re-derives every record from the user's completed history, oldest first.
 *
 * Records are a running maximum, so they can only be appended to cheaply —
 * there is no way to "subtract" a session from them. Without this, deleting a
 * workout left its records in place pointing at a session that no longer
 * existed, and fixing a typo (a 1,000 lb bench entered by a slipped thumb) in
 * the history editor left the typo as a permanent PR. Edit and delete call
 * this after their write, inside the same transaction.
 *
 * O(sessions), which is fine at this app's scale and only runs on corrections.
 */
export async function rebuildPersonalRecords(tx: Tx, userId: string): Promise<UserPersonalRecords> {
  const sessions = await tx
    .select({
      id: workoutSessions.id,
      completedAt: workoutSessions.completedAt,
      performance: sql<Record<string, ExercisePerformance> | null>`${workoutSessions.performanceData} -> 'performance'`,
      templateSnapshot: sql<WorkoutSessionData['templateSnapshot'] | null>`${workoutSessions.performanceData} -> 'templateSnapshot'`,
    })
    .from(workoutSessions)
    .where(and(eq(workoutSessions.userId, userId), isNotNull(workoutSessions.completedAt)))
    .orderBy(asc(workoutSessions.completedAt));

  let records: UserPersonalRecords = {};
  for (const session of sessions) {
    if (!session.performance || !session.completedAt) continue;
    const snapshot = session.templateSnapshot ?? ({ exercises: [] } as unknown as WorkoutSessionData['templateSnapshot']);
    const found = detectSessionPRs(session.performance, { ...snapshot, exercises: snapshot.exercises ?? [] }, records, session.id);
    if (found.length > 0) records = updatePersonalRecords(records, found, session.completedAt);
  }

  await tx
    .update(userStats)
    .set({ personalRecords: records })
    .where(eq(userStats.userId, userId));

  return records;
}
