import {NextRequest} from 'next/server';
import { ADHOC_TEMPLATE_ID } from '@/lib/adhoc';
import { getUserId } from '@/lib/auth';
import { db } from '@/lib/db';
import { users, workoutSessions, workoutTemplates } from '@/lib/db/schema';
import { getActiveWorkout } from '@/lib/workout/activeWorkout';
import { convertWorkoutJson } from '@/lib/workout/convertUnits';
import { and, eq } from 'drizzle-orm';
import { boundedAny, MAX_ACTIVE_SESSION_JSON_BYTES } from '@/lib/validation/activeSession';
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
import { takePlannedSession } from '@/lib/workout/plannedSession';
import { recomputePerformanceVolume } from '@/lib/volume';
import { grantCompletionRewards } from '@/lib/workout/rewards';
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

/**
 * The finishing device's own copy of the workout.
 *
 * Without it the server completes whatever it last stored, so the phone had to
 * PATCH first — and when the server held no active session (discarded or
 * finished elsewhere, or a lost response) the phone could not tell "already
 * saved" from "never saved" and dropped its sets either way. With it, the
 * workout the person is holding is what gets saved; the idempotency key still
 * stops a genuine repeat from saving twice.
 */
const snapshotSchema = z
  .object({
    templateId: z.string().min(1).max(200),
    templateName: z.string().max(200),
    startedAt: z.string().datetime({ offset: true }).optional(),
    originalTemplate: boundedAny(),
    modifiedTemplate: boundedAny().nullish(),
    performance: z.record(boundedAny()),
    sessionNotes: z.string().max(10000).optional(),
    accumulatedSeconds: z.number().min(0).max(86400 * 7).optional(),
  })
  .refine((v) => (JSON.stringify(v) ?? '').length <= MAX_ACTIVE_SESSION_JSON_BYTES * 2, 'Snapshot is too large')
  .refine((v) => v.originalTemplate && typeof v.originalTemplate === 'object', 'originalTemplate must be an object');

const completeSessionSchema = z.object({
  duration: z.number().min(0).max(86400).optional(),
  notes: z.string().max(10000).optional(),
  completedAt: z.string().datetime({ offset: true }).optional(),
  snapshot: snapshotSchema.optional(),
  /**
   * The unit the snapshot's weights are in. A workout finished offline may
   * arrive after the account switched units on another device.
   */
  useMetric: z.boolean().optional(),
});

/** Machine-readable reason a completion found nothing to save. */
const NO_ACTIVE_SESSION = 'no_active_session';

export async function POST(request: NextRequest) {
  try {
    const userId = await getUserId();
    if (!userId) return errorResponse('Unauthorized', 401);

    const body = await request.json();
    const validationResult = completeSessionSchema.safeParse(body);
    if (!validationResult.success) {
      return errorResponse('Invalid completion data', 400, validationResult.error.errors);
    }

    const { duration, notes, completedAt, useMetric } = validationResult.data;
    let { snapshot } = validationResult.data;
    // A future timestamp would anchor the streak on a day that hasn't
    // happened. Small client clock skew is tolerated, as in /api/session/log.
    if (completedAt && new Date(completedAt).getTime() > Date.now() + 5 * 60 * 1000) {
      return errorResponse('completedAt cannot be in the future', 400);
    }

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

      const [user] = await tx
        .select({ useMetric: users.useMetric })
        .from(users)
        .where(eq(users.id, userId))
        .for('no key update'); // no unit change until this workout is in
      if (snapshot && user && useMetric !== undefined && useMetric !== user.useMetric) {
        snapshot = convertWorkoutJson(snapshot, user.useMetric);
      }

      const active = await getActiveWorkout(tx, userId);
      const stored = active?.data ?? null;

      if (!stored && !snapshot) {
        throw new Error('No active workout session found');
      }

      /*
       * The stored session is only "this workout" if it is the one the
       * snapshot describes: same template and the same start, to the second.
       * Only then is it cleared — a different workout started elsewhere since
       * must survive this one being saved.
       */
      const storedStart = active?.startedAt ?? null;
      const snapshotStart = snapshot?.startedAt ? new Date(snapshot.startedAt) : null;
      const isSameWorkout =
        !!stored &&
        (!snapshot ||
          (stored.templateId === snapshot.templateId &&
            (!snapshotStart || !storedStart || Math.abs(snapshotStart.getTime() - storedStart.getTime()) < 1000)));

      const activeSessionData: ActiveWorkoutSessionData = snapshot
        ? {
            ...(isSameWorkout ? stored! : {}),
            templateId: snapshot.templateId,
            templateName: snapshot.templateName,
            originalTemplate: snapshot.originalTemplate,
            modifiedTemplate: snapshot.modifiedTemplate ?? undefined,
            performance: snapshot.performance,
            exerciseProgress: {},
            sessionNotes: snapshot.sessionNotes ?? '',
            accumulatedSeconds: snapshot.accumulatedSeconds,
            startedAt: snapshotStart ?? storedStart ?? new Date(),
            pausedTime: 0,
            isTimerActive: false,
            version: stored?.version ?? 1,
            lastUpdated: new Date(),
          } as ActiveWorkoutSessionData
        : stored!;
      const startedAt = snapshotStart ?? storedStart;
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
          : startedAt
            ? Math.floor((completionTime.getTime() - startedAt.getTime()) / 1000)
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

      // Ad-hoc workouts have no saved template to point at, and a snapshot may
      // name one that has since been deleted (or was never this user's).
      let workoutTemplateId: string | null = null;
      if (activeSessionData.templateId !== ADHOC_TEMPLATE_ID) {
        const [owned] = await tx
          .select({ id: workoutTemplates.id })
          .from(workoutTemplates)
          .where(and(eq(workoutTemplates.id, activeSessionData.templateId), eq(workoutTemplates.userId, userId)));
        workoutTemplateId = owned?.id ?? null;
      }

      // Planned for today and now done: the plan becomes this session instead of
      // staying on the schedule beside it.
      const timeZone = await getUserTimeZone(userId, tx);
      const planned = workoutTemplateId
        ? await takePlannedSession(tx, { userId, templateId: workoutTemplateId, completedAt: completionTime, timeZone })
        : null;

      const [createdSession] = await tx
        .insert(workoutSessions)
        .values({
          userId,
          workoutTemplateId,
          completedAt: completionTime,
          duration: sessionDuration,
          scheduledAt: planned?.scheduledAt ?? null,
          notes: notes || activeSessionData.sessionNotes || planned?.notes || null,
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
        clearActiveWorkout: isSameWorkout,
      });

      // Records, achievements and XP commit with the session, and so does
      // the idempotency response: see grantCompletionRewards.
      const rewards = await grantCompletionRewards(tx, {
        userId,
        sessionId: createdSession.id,
        performance: performanceData,
        template: finalTemplate,
        completedAt: completionTime,
        completedSets: metrics.completedSets,
      });

      const payload = {
        session: { ...createdSession, personalRecords: rewards.newPRs.length, xpAwarded: rewards.workoutXP },
        message: 'Workout completed successfully',
        achievements: rewards.achievements,
        newPRs: rewards.newPRs,
        workoutXP: rewards.workoutXP,
        totalAwarded: rewards.totalAwarded,
      };

      if (idempotencyKey) {
        await recordIdempotentResponse(userId, idempotencyKey, ENDPOINT, payload, tx);
      }

      return { kind: 'ok' as const, payload };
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

    // Opportunistic housekeeping; failures here are swallowed internally.
    if (idempotencyKey) void pruneIdempotencyKeys();

    const payload = result.payload;
    return successResponse(payload);
  } catch (error) {
    const errorMessage = error instanceof Error ? error.message : 'Unknown error';
    // "No active workout session" is a normal condition, not a server error:
    // it is what a replayed completion hits after the session was cleared
    // elsewhere, and the outbox retries 5xx forever. 409 tells it to drop the
    // entry; the double-log race is closed by the idempotency key above.
    if (errorMessage === 'No active workout session found') {
      return errorResponse('No active workout session', 409, { code: NO_ACTIVE_SESSION });
    }
    // Deliberately not interpolated into the response: exception text can
    // carry SQL fragments. errorResponse logs the details server-side.
    return errorResponse('Failed to complete active session', 500, { message: errorMessage });
  }
}
