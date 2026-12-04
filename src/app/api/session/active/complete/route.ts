import {NextRequest} from 'next/server';
import { ADHOC_TEMPLATE_ID } from '@/lib/adhoc';
import { getUserId } from '@/lib/auth';
import { db } from '@/lib/db';
import { workoutSessions, userStats } from '@/lib/db/schema';
import { eq } from 'drizzle-orm';
import { getUserTimeZone } from '@/lib/userTimeZone';
import {
  computeStreakFromHistory,
  getStreakBaseline,
  recordWorkoutCompletion,
} from '@/lib/workout/completion';
import {
  ActiveWorkoutSessionData,
  WorkoutSessionData,
} from '@/types/workout';
import { calculateSessionMetrics, convertExerciseProgressToPerformance } from '@/utils/workoutJsonUtils';
import { recomputePerformanceVolume } from '@/lib/volume';
import { updateUserAchievements, updateUniqueExercisesCount } from '@/lib/achievements';
import { processWorkoutSessionPRs } from '@/utils/personalRecords';
import { awardWorkoutXP } from '@/lib/xp';
import {
  findIdempotentResponse,
  claimIdempotencyKey,
  getIdempotencyKey,
  pruneIdempotencyKeys,
  recordIdempotentResponse,
} from '@/lib/idempotency';
import { z } from 'zod';
import { errorResponse, successResponse } from '@/lib/api/response';

const ENDPOINT = 'session/active/complete';

const completeSessionSchema = z.object({
  duration: z.number().min(0).max(86400).optional(),
  notes: z.string().max(10000).optional(),
  completedAt: z.string().datetime({ offset: true }).optional(),
});

export async function POST(request: NextRequest) {
  try {
    const userId = await getUserId();
    if (!userId) return errorResponse('Unauthorized', 401);

    const body = await request.json();
    const validationResult = completeSessionSchema.safeParse(body);
    if (!validationResult.success) {
      return errorResponse('Invalid completion data', 400, validationResult.error.errors);
    }

    const { duration, notes, completedAt } = validationResult.data;

    // Offline clients replay this request; without the dedupe below a workout
    // completed with no signal would be logged twice, permanently inflating
    // volume, streak and XP.
    const idempotencyKey = getIdempotencyKey(request);
    if (idempotencyKey) {
      const existing = await findIdempotentResponse(userId, idempotencyKey, ENDPOINT);
      if (existing) {
        return successResponse({
          ...(existing.response as Record<string, unknown>),
          deduplicated: true,
        });
      }
    }

    const result = await db.transaction(async (tx) => {
      // Claim the key inside the transaction: INSERT ON CONFLICT DO NOTHING
      // both tests and takes it in one statement, so two concurrent replays
      // can no longer both miss the pre-flight read and both log a session.
      if (idempotencyKey) {
        const claim = await claimIdempotencyKey(tx, userId, idempotencyKey, ENDPOINT);
        if (claim.status === 'replay') return { kind: 'replay' as const, response: claim.response };
        if (claim.status === 'in-flight') return { kind: 'conflict' as const };
      }

      const [stats] = await tx
        .select({
          activeWorkoutId: userStats.activeWorkoutId,
          activeWorkoutData: userStats.activeWorkoutData,
          activeWorkoutStartedAt: userStats.activeWorkoutStartedAt,
        })
        .from(userStats)
        .where(eq(userStats.userId, userId));

      if (!stats?.activeWorkoutId || !stats.activeWorkoutData) {
        throw new Error('No active workout session found');
      }

      const activeSessionData = stats.activeWorkoutData as ActiveWorkoutSessionData;
      const completionTime = completedAt ? new Date(completedAt) : new Date();

      // Prefer the client's own elapsed count, then the tracked active seconds.
      // The wall-clock fallback subtracted `pausedTime` from a millisecond
      // difference while `pausedTime` was in seconds, so a paused workout came
      // out essentially un-subtracted; it is now only a last resort.
      const trackedSeconds =
        activeSessionData.accumulatedSeconds ??
        (activeSessionData.pausedTime || 0);

      const sessionDuration =
        duration ??
        (trackedSeconds > 0
          ? Math.floor(trackedSeconds)
          : stats.activeWorkoutStartedAt
            ? Math.floor(
                (completionTime.getTime() - stats.activeWorkoutStartedAt.getTime()) / 1000
              )
            : 0);

      const finalTemplate = activeSessionData.modifiedTemplate || activeSessionData.originalTemplate;

      let performanceData = activeSessionData.performance;
      if (Object.keys(performanceData).length === 0 && activeSessionData.exerciseProgress && Object.keys(activeSessionData.exerciseProgress).length > 0) {
        performanceData = convertExerciseProgressToPerformance(activeSessionData.exerciseProgress, finalTemplate);
      }

      // Recompute volume from the sets before trusting any stored total: the
      // tracker maintains correct per-side totals, but a stale or legacy blob
      // may not — and this number feeds lifetime stats, PRs and achievements.
      const recomputed = recomputePerformanceVolume(performanceData, finalTemplate);
      performanceData = recomputed.performance;

      const metrics = calculateSessionMetrics(performanceData);

      const sessionData: WorkoutSessionData = {
        templateSnapshot: finalTemplate,
        performance: performanceData,
        metrics,
        environment: {},
        timeline: [],
      };

      const [createdSession] = await tx
        .insert(workoutSessions)
        .values({
          userId,
          // Ad-hoc workouts have no saved template to point at.
          workoutTemplateId: activeSessionData.templateId === ADHOC_TEMPLATE_ID ? null : activeSessionData.templateId,
          completedAt: completionTime,
          duration: sessionDuration,
          notes: notes || activeSessionData.sessionNotes,
          performanceData: sessionData,
          totalVolume: metrics.totalVolume,
          // Completed, not attempted — matches what the summary screen reports
          // and what /api/session/log has always stored. See WorkoutTotals.
          totalSets: metrics.completedSets,
          totalExercises: metrics.totalExercises,
          personalRecords: metrics.personalRecords?.length || 0,
        })
        .returning();

      // Recomputed from history rather than incremented from `lastWorkoutAt`:
      // sessions can also be inserted into the past via /api/session/log, and an
      // incremental count cannot see a gap that was filled in behind it.
      const timeZone = await getUserTimeZone(userId, tx);
      const streak = await computeStreakFromHistory(
        tx,
        userId,
        timeZone,
        await getStreakBaseline(tx, userId)
      );

      await recordWorkoutCompletion(tx, {
        userId,
        timeZone,
        totals: {
          totalVolume: metrics.totalVolume,
          totalSets: metrics.completedSets,
          totalExercises: metrics.totalExercises,
        },
        durationSeconds: sessionDuration,
        completionTime,
        streak,
        clearActiveWorkout: true,
      });

      // PRs inside the same transaction: outside it, a concurrent completion's
      // read-modify-write on userStats.personalRecords could interleave and
      // silently lose a record.
      let txNewPRs: any[] = [];
      try {
        const prResult = await processWorkoutSessionPRs(
          userId,
          createdSession.id,
          performanceData,
          finalTemplate,
          tx,
          completionTime,
        );
        txNewPRs = prResult.newPRs;
        // Stored so deleting the session takes back exactly what it earned.
        if (txNewPRs.length > 0) {
          await tx
            .update(workoutSessions)
            .set({ personalRecords: txNewPRs.length })
            .where(eq(workoutSessions.id, createdSession.id));
        }
      } catch (prError) {
        console.error('Error processing PRs for completed session:', prError);
      }

      return { kind: 'ok' as const, session: createdSession, newPRs: txNewPRs };
    });

    if (result.kind === 'replay') {
      return successResponse({
        ...(result.response as Record<string, unknown>),
        deduplicated: true,
      });
    }
    if (result.kind === 'conflict') {
      return errorResponse('A request with this Idempotency-Key is already in progress or has already completed', 409);
    }

    const { session, newPRs } = result;

    let achievementResult = { newAchievements: [] as string[], totalAchievements: 0, pointsAwarded: 0, progress: {} as Record<string, number> };
    try {
      // Update unique exercises count first, then check achievements
      // (achievements depend on the updated uniqueExercises count)
      await updateUniqueExercisesCount(userId);
      achievementResult = await updateUserAchievements(userId);
    } catch (achievementError) {
      console.error('Error updating achievements:', achievementError);
    }

    // Award workout XP
    let workoutXP = 100;
    try {
      workoutXP = await awardWorkoutXP(userId, { newPRs: newPRs.length, completedSets: session.totalSets ?? 0 });
    } catch (xpError) {
      console.error('Error awarding workout XP:', xpError);
    }

    const totalAwarded = achievementResult.pointsAwarded + workoutXP;

    const payload = {
      session,
      message: 'Workout completed successfully',
      achievements: achievementResult,
      newPRs,
      workoutXP,
      totalAwarded,
    };

    if (idempotencyKey) {
      // Stored after the work is done, so a crash mid-transaction leaves the key
      // unrecorded and the retry genuinely re-runs.
      await recordIdempotentResponse(userId, idempotencyKey, ENDPOINT, payload);
      // Opportunistic housekeeping; failures here are swallowed internally.
      void pruneIdempotencyKeys();
    }

    return successResponse(payload);
  } catch (error) {
    const errorMessage = error instanceof Error ? error.message : 'Unknown error';
    // "No active workout session" is a normal condition, not a server error:
    // it is what a replayed completion hits after the session was cleared
    // elsewhere, and the outbox retries 5xx forever. 409 tells it to drop the
    // entry; the double-log race is closed by the idempotency key above.
    if (errorMessage === 'No active workout session found') {
      return errorResponse('No active workout session', 409);
    }
    // Deliberately not interpolated into the response: exception text can
    // carry SQL fragments. errorResponse logs the details server-side.
    return errorResponse('Failed to complete active session', 500, { message: errorMessage });
  }
}
