import { and, eq } from 'drizzle-orm';
import { getUserId } from '@/lib/auth';
import { db } from '@/lib/db';
import { userExercises } from '@/lib/db/schema';
import { errorResponse, successResponse } from '@/lib/api/response';

/**
 * Removes a custom exercise from the picker. Workouts that used it keep it:
 * they store the name, not this row.
 */
export async function DELETE(_request: Request, { params }: { params: Promise<{ exerciseId: string }> }) {
  try {
    const userId = await getUserId();
    if (!userId) return errorResponse('Unauthorized', 401);
    const { exerciseId } = await params;
    if (!/^[0-9a-f-]{36}$/i.test(exerciseId)) return errorResponse('Exercise not found', 404);

    const removed = await db
      .delete(userExercises)
      .where(and(eq(userExercises.id, exerciseId), eq(userExercises.userId, userId)))
      .returning({ id: userExercises.id });
    if (removed.length === 0) return errorResponse('Exercise not found', 404);
    return successResponse({ deleted: exerciseId });
  } catch (error) {
    console.error('Failed to delete exercise:', error);
    return errorResponse('Failed to delete the exercise', 500);
  }
}
