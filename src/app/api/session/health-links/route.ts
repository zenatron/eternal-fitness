import { z } from 'zod';
import { getUserId } from '@/lib/auth';
import { db } from '@/lib/db';
import { errorResponse, successResponse } from '@/lib/api/response';
import { applyHealthLinks, healthLinkSchema } from '@/lib/workout/healthLinks';

/**
 * Attach Apple Health workouts to sessions: one right after a workout, or a
 * few hundred from a history backfill.
 *
 * POST /api/session/health-links { links: [{ sessionId, workoutId, ... }] }
 * → { results: [{ sessionId, status: linked | conflict | notFound }] }
 */
const bodySchema = z.object({ links: z.array(healthLinkSchema).min(1).max(500) });

export async function POST(request: Request) {
  try {
    const userId = await getUserId();
    if (!userId) return errorResponse('Unauthorized', 401);
    const parsed = bodySchema.safeParse(await request.json());
    if (!parsed.success) return errorResponse('Invalid links', 400, parsed.error.errors);
    const results = await applyHealthLinks(db, userId, parsed.data.links);
    return successResponse({ results });
  } catch (error) {
    console.error('Failed to link Health workouts:', error);
    return errorResponse('Failed to link Health workouts', 500);
  }
}
