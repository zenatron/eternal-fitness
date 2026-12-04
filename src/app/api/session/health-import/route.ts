import { z } from 'zod';
import { getUserId } from '@/lib/auth';
import { db } from '@/lib/db';
import { errorResponse, successResponse } from '@/lib/api/response';
import { healthWorkoutSchema, importHealthWorkouts } from '@/lib/workout/healthImport';

/**
 * Add cardio the Watch recorded as sessions.
 *
 * POST /api/session/health-import { workouts: [...] }
 * → { results: [{ workoutId, status: imported | exists | invalid, sessionId? }] }
 */
const bodySchema = z.object({ workouts: z.array(healthWorkoutSchema).min(1).max(200) });

export async function POST(request: Request) {
  try {
    const userId = await getUserId();
    if (!userId) return errorResponse('Unauthorized', 401);
    const parsed = bodySchema.safeParse(await request.json());
    if (!parsed.success) return errorResponse('Invalid workouts', 400, parsed.error.errors);
    const results = await importHealthWorkouts(db, userId, parsed.data.workouts);
    return successResponse({ results });
  } catch (error) {
    console.error('Failed to import Health workouts:', error);
    return errorResponse('Failed to import Health workouts', 500);
  }
}
