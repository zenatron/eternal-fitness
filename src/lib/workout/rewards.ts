import { eq } from 'drizzle-orm';
import { workoutSessions } from '@/lib/db/schema';
import { applyAchievements, applyUniqueExercisesCount, type AchievementUpdate } from '@/lib/achievements';
import { awardWorkoutXP } from '@/lib/xp';
import { processWorkoutSessionPRs } from '@/utils/personalRecords';
import { syncSetEntries } from '@/lib/workout/setEntries';
import type { PRUpdate } from '@/types/personalRecords';
import type { ExercisePerformance, WorkoutSessionData } from '@/types/workout';
import type { Tx } from '@/lib/workout/completion';

/**
 * What finishing a workout earns: records, achievements and XP.
 *
 * All three completion routes (live, retro-logged, scheduled) used to grant
 * these *after* committing the session, each wrapped in its own try/catch. A
 * failure there left a saved workout that had earned XP it never got, and the
 * response reported a default 100 XP regardless. A crash between the commit
 * and recording the idempotency response also turned every retry into a 409.
 *
 * Now they run inside the caller's transaction:
 *
 * - XP is part of the transaction proper. If it cannot be written, the
 *   workout is not saved either and the client retries the whole thing.
 * - Records and achievements each run in a savepoint. A bug in either must
 *   not stop a workout from being saved, so a failure rolls back only that
 *   piece, and the response says honestly that nothing was earned from it.
 */
export interface CompletionRewards {
  newPRs: PRUpdate[];
  achievements: AchievementUpdate;
  workoutXP: number;
  totalAwarded: number;
}

const NO_ACHIEVEMENTS: AchievementUpdate = {
  newAchievements: [],
  totalAchievements: 0,
  pointsAwarded: 0,
  progress: {} as AchievementUpdate['progress'],
};

export async function grantCompletionRewards(
  tx: Tx,
  args: {
    userId: string;
    sessionId: string;
    performance: { [exerciseId: string]: ExercisePerformance } | null | undefined;
    template: WorkoutSessionData['templateSnapshot'] | null | undefined;
    completedAt: Date;
    completedSets: number;
  },
): Promise<CompletionRewards> {
  const { userId, sessionId, performance, template, completedAt, completedSets } = args;

  // Set rows are part of the session itself, not a reward: no savepoint.
  await syncSetEntries(tx, sessionId);

  let newPRs: PRUpdate[] = [];
  if (performance && template && Object.keys(performance).length > 0) {
    try {
      newPRs = await tx.transaction(async (sp) => {
        const { newPRs: found } = await processWorkoutSessionPRs(userId, sessionId, performance, template, sp as Tx, completedAt);
        // Stored so deleting the session takes back exactly what it earned.
        if (found.length > 0) {
          await sp.update(workoutSessions).set({ personalRecords: found.length }).where(eq(workoutSessions.id, sessionId));
        }
        return found;
      });
    } catch (error) {
      console.error('Records could not be processed; saving the workout without them:', error);
      newPRs = [];
    }
  }

  let achievements = NO_ACHIEVEMENTS;
  try {
    achievements = await tx.transaction(async (sp) => {
      // Achievements read uniqueExercises, so the count goes first.
      await applyUniqueExercisesCount(sp as Tx, userId);
      return applyAchievements(sp as Tx, userId);
    });
  } catch (error) {
    console.error('Achievements could not be updated; saving the workout without them:', error);
    achievements = NO_ACHIEVEMENTS;
  }

  const workoutXP = await awardWorkoutXP(userId, sessionId, { newPRs, completedSets }, tx);

  return { newPRs, achievements, workoutXP, totalAwarded: achievements.pointsAwarded + workoutXP };
}
