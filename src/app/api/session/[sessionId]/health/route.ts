import { getUserId } from '@/lib/auth';
import { db } from '@/lib/db';
import { errorResponse, successResponse } from '@/lib/api/response';
import { clearHealthLink } from '@/lib/workout/healthLinks';

/** DELETE /api/session/:id/health — unlink the session's Apple Health workout. */
export async function DELETE(_request: Request, { params }: { params: Promise<{ sessionId: string }> }) {
  try {
    const userId = await getUserId();
    if (!userId) return errorResponse('Unauthorized', 401);
    const { sessionId } = await params;
    if (!(await clearHealthLink(db, userId, sessionId))) return errorResponse('Session not found', 404);
    return successResponse({ unlinked: true });
  } catch (error) {
    console.error('Failed to unlink Health workout:', error);
    return errorResponse('Failed to unlink Health workout', 500);
  }
}
