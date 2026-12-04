import {NextRequest} from 'next/server';
import { getUserId } from '@/lib/auth';
import { db } from '@/lib/db';
import { workoutTemplates } from '@/lib/db/schema';
import { eq, and } from 'drizzle-orm';
import {
  clearActiveWorkout,
  getActiveWorkout,
  startActiveWorkout,
  updateActiveWorkout,
} from '@/lib/workout/activeWorkout';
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

    const active = await getActiveWorkout(db, userId);
    if (!active) return successResponse({ activeSession: null });

    return successResponse({
      activeSession: { ...active.data, startedAt: active.startedAt },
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

    const existing = await getActiveWorkout(db, userId);
    if (existing) {
      return errorResponse('User already has an active workout session', 409, {
        activeWorkoutId: existing.templateId,
        startedAt: existing.startedAt,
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

    // The pre-check above is for the friendly payload; the primary key is
    // what stops two racing starts from both winning.
    if (!(await startActiveWorkout(db, userId, templateId, activeSessionData, now))) {
      const winner = await getActiveWorkout(db, userId);
      return errorResponse('User already has an active workout session', 409, {
        activeWorkoutId: winner?.templateId,
        startedAt: winner?.startedAt,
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

    const active = await getActiveWorkout(db, userId);
    if (!active) return errorResponse('No active workout session found', 404);

    const currentSessionData = active.data;
    const now = new Date();
    const currentVersion = active.version;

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
     * cannot see a second device that writes between this request's read and
     * write; the version condition closes that window, so exactly one of two
     * racing PATCHes wins and the loser gets a 409 with the winner's version.
     */
    const updated = await updateActiveWorkout(db, userId, currentVersion, updatedSessionData);

    if (!updated) {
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

    await clearActiveWorkout(db, userId);

    return successResponse({ message: 'Active workout session ended successfully' });
  } catch (error) {
    return errorResponse('Failed to end active session', 500);
  }
}
