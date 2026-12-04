import {NextRequest} from 'next/server';
import { getUserId } from '@/lib/auth';
import { db } from '@/lib/db';
import { userStats, workoutTemplates } from '@/lib/db/schema';
import { eq, and, sql } from 'drizzle-orm';
import {
  ActiveWorkoutSessionData,
  WorkoutTemplateData,
} from '@/types/workout';
import { z } from 'zod';
import { ADHOC_TEMPLATE_ID } from '@/lib/adhoc';
import { updateSessionSchema } from '@/lib/validation/activeSession';
import { errorResponse, successResponse } from '@/lib/api/response';

const startSessionSchema = z.object({
  templateId: z.string(),
  templateName: z.string(),
  template: z
    .any()
    .refine(
      (value) => value && typeof value === 'object' && !Array.isArray(value),
      'Template must be an object'
    )
    .refine(
      // The template is snapshotted verbatim into the user's active-workout
      // blob and rewritten on every set sync; an unbounded payload here lets a
      // rogue client park arbitrary bytes in a hot row. Real templates are a
      // few tens of KB.
      (value) => JSON.stringify(value).length <= 512 * 1024,
      'Template is too large'
    ),
});

export async function GET() {
  try {
    const userId = await getUserId();
    if (!userId) return errorResponse('Unauthorized', 401);

    const [stats] = await db
      .select({
        activeWorkoutId: userStats.activeWorkoutId,
        activeWorkoutData: userStats.activeWorkoutData,
        activeWorkoutStartedAt: userStats.activeWorkoutStartedAt,
      })
      .from(userStats)
      .where(eq(userStats.userId, userId));

    if (!stats?.activeWorkoutId || !stats.activeWorkoutData) {
      return successResponse({ activeSession: null });
    }

    const activeSessionData = stats.activeWorkoutData as ActiveWorkoutSessionData;

    return successResponse({
      activeSession: {
        ...activeSessionData,
        startedAt: stats.activeWorkoutStartedAt,
      },
    });
  } catch (error) {
    return errorResponse('Failed to fetch active session', 500);
  }
}

export async function POST(request: NextRequest) {
  try {
    const userId = await getUserId();
    if (!userId) return errorResponse('Unauthorized', 401);

    const body = await request.json();
    const validationResult = startSessionSchema.safeParse(body);
    if (!validationResult.success) {
      return errorResponse('Invalid session data', 400, validationResult.error.errors);
    }

    const { templateId, templateName, template } = validationResult.data;

    const [existingStats] = await db
      .select({
        activeWorkoutId: userStats.activeWorkoutId,
        activeWorkoutStartedAt: userStats.activeWorkoutStartedAt,
      })
      .from(userStats)
      .where(eq(userStats.userId, userId));

    if (existingStats?.activeWorkoutId) {
      return errorResponse('User already has an active workout session', 409, {
        activeWorkoutId: existingStats.activeWorkoutId,
        startedAt: existingStats.activeWorkoutStartedAt,
      });
    }

    // An ad-hoc workout (started empty, exercises added as you go) has no
    // saved template behind it; its snapshot is the only template there is.
    if (templateId !== ADHOC_TEMPLATE_ID) {
      const [workoutTemplate] = await db
        .select({ id: workoutTemplates.id })
        .from(workoutTemplates)
        .where(and(eq(workoutTemplates.id, templateId), eq(workoutTemplates.userId, userId)));

      if (!workoutTemplate) {
        return errorResponse('Template not found or not owned by user', 404);
      }
    }

    const now = new Date();
    const activeSessionData: ActiveWorkoutSessionData = {
      templateId,
      templateName,
      originalTemplate: template as WorkoutTemplateData,
      startedAt: now,
      pausedTime: 0,
      isTimerActive: true,
      performance: {},
      exerciseProgress: {},
      sessionNotes: '',
      version: 1,
      lastUpdated: now,
    };

    /*
     * Conditional upsert instead of the check-then-write above: the WHERE on
     * the conflict path only overwrites when no active workout exists, so two
     * racing POSTs cannot both win — the loser's update matches zero rows and
     * gets the same 409 as the pre-check. The pre-check stays for the friendly
     * error payload; this is what actually enforces it.
     */
    const started = await db
      .insert(userStats)
      .values({
        userId,
        activeWorkoutId: templateId,
        activeWorkoutData: activeSessionData,
        activeWorkoutStartedAt: now,
        totalWorkouts: 0,
        totalSets: 0,
        totalExercises: 0,
        totalVolume: 0,
        totalTrainingHours: 0,
        currentStreak: 0,
        longestStreak: 0,
        activeWeeks: 0,
        uniqueExercises: 0,
      })
      .onConflictDoUpdate({
        target: userStats.userId,
        set: {
          activeWorkoutId: templateId,
          activeWorkoutData: activeSessionData,
          activeWorkoutStartedAt: now,
        },
        setWhere: sql`${userStats.activeWorkoutId} IS NULL`,
      })
      .returning({ activeWorkoutId: userStats.activeWorkoutId });

    if (started.length === 0) {
      const [lost] = await db
        .select({
          activeWorkoutId: userStats.activeWorkoutId,
          activeWorkoutStartedAt: userStats.activeWorkoutStartedAt,
        })
        .from(userStats)
        .where(eq(userStats.userId, userId));
      return errorResponse('User already has an active workout session', 409, {
        activeWorkoutId: lost?.activeWorkoutId,
        startedAt: lost?.activeWorkoutStartedAt,
      });
    }

    return successResponse({
      activeSession: activeSessionData,
      message: 'Active workout session started successfully',
    });
  } catch (error) {
    return errorResponse('Failed to start active session', 500);
  }
}

export async function PATCH(request: NextRequest) {
  try {
    const userId = await getUserId();
    if (!userId) return errorResponse('Unauthorized', 401);

    const body = await request.json();
    const validationResult = updateSessionSchema.safeParse(body);
    if (!validationResult.success) {
      return errorResponse('Invalid update data', 400, validationResult.error.errors);
    }

    const updates = validationResult.data;

    const [stats] = await db
      .select({
        activeWorkoutId: userStats.activeWorkoutId,
        activeWorkoutData: userStats.activeWorkoutData,
        activeWorkoutStartedAt: userStats.activeWorkoutStartedAt,
      })
      .from(userStats)
      .where(eq(userStats.userId, userId));

    if (!stats?.activeWorkoutId || !stats.activeWorkoutData) {
      return errorResponse('No active workout session found', 404);
    }

    const currentSessionData = stats.activeWorkoutData as ActiveWorkoutSessionData;
    const now = new Date();
    // Rows written before versioning existed read as 1; every writer since
    // stamps an explicit version.
    const currentVersion = currentSessionData.version ?? 1;

    if (updates.version && updates.version !== currentVersion) {
      return errorResponse('Session data has been modified by another client', 409, {
        currentVersion,
        providedVersion: updates.version,
      });
    }

    if (!currentSessionData.templateId || !currentSessionData.originalTemplate) {
      return errorResponse('Invalid session data structure', 400);
    }

    // `lastPauseTime` and `segmentStartedAt` are explicitly nullable: an
    // undefined field means "not sent, keep current", while an explicit null
    // means "clear it". Collapsing the two would leave a stale segment start
    // behind after a pause and corrupt the elapsed-time calculation.
    const updatedSessionData: ActiveWorkoutSessionData = {
      ...currentSessionData,
      ...updates,
      lastPauseTime:
        updates.lastPauseTime === undefined
          ? currentSessionData.lastPauseTime
          : updates.lastPauseTime === null
            ? undefined
            : new Date(updates.lastPauseTime),
      segmentStartedAt:
        updates.segmentStartedAt === undefined
          ? currentSessionData.segmentStartedAt
          : updates.segmentStartedAt === null
            ? undefined
            : new Date(updates.segmentStartedAt),
      version: currentVersion + 1,
      lastUpdated: now,
    };

    /*
     * Compare-and-set, not just check-then-write. The in-JS version check above
     * cannot see a second tab that writes between this request's read and
     * write; the WHERE clause closes that window, so exactly one of two racing
     * PATCHes wins and the loser gets a 409 with the winner's version.
     */
    const updated = await db
      .update(userStats)
      .set({ activeWorkoutData: updatedSessionData })
      .where(and(
        eq(userStats.userId, userId),
        sql`${userStats.activeWorkoutData} ->> 'version' = ${String(currentVersion)}`,
      ))
      .returning({ userId: userStats.userId });

    if (updated.length === 0) {
      return errorResponse('Session data has been modified by another client', 409, {
        currentVersion: currentVersion + 1,
        providedVersion: updates.version ?? currentVersion,
      });
    }

    return successResponse({
      activeSession: updatedSessionData,
      message: 'Active workout session updated successfully',
    });
  } catch (error) {
    return errorResponse('Failed to update active session', 500);
  }
}

export async function DELETE() {
  try {
    const userId = await getUserId();
    if (!userId) return errorResponse('Unauthorized', 401);

    await db
      .update(userStats)
      .set({
        activeWorkoutId: null,
        activeWorkoutData: null,
        activeWorkoutStartedAt: null,
      })
      .where(eq(userStats.userId, userId));

    return successResponse({ message: 'Active workout session ended successfully' });
  } catch (error) {
    return errorResponse('Failed to end active session', 500);
  }
}
