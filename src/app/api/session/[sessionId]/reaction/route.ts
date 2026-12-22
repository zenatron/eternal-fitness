import { z } from 'zod';
import { getUserId } from '@/lib/auth';
import { errorResponse, successResponse } from '@/lib/api/response';
import { REACTIONS, react, unreact } from '@/lib/reactions';
import { sendPushToUser } from '@/lib/push';

type Params = { params: Promise<{ sessionId: string }> };

const idSchema = z.string().uuid();
const bodySchema = z.object({ kind: z.enum(REACTIONS) });

/** Cheer someone's workout, or change the cheer. PUT /api/session/:id/reaction */
export async function PUT(request: Request, { params }: Params) {
  try {
    const userId = await getUserId();
    if (!userId) return errorResponse('Unauthorized', 401);

    const { sessionId } = await params;
    const parsed = bodySchema.safeParse(await request.json().catch(() => null));
    if (!parsed.success) return errorResponse('Invalid reaction', 400);
    if (!idSchema.safeParse(sessionId).success) return errorResponse('Workout not found', 404);

    const result = await react(userId, sessionId, parsed.data.kind);
    if (result.status === 'not-found') return errorResponse('Workout not found', 404);
    if (result.status === 'own') return errorResponse('You can only cheer other people’s workouts', 400);

    // The cheer is saved either way; the notification is a courtesy.
    if (result.notify) {
      sendPushToUser(result.notify.userId, result.notify.payload)
        .catch((error) => console.error('Reaction push failed:', error));
    }
    return successResponse({ kind: parsed.data.kind });
  } catch (error) {
    console.error('Reaction failed:', error);
    return errorResponse('Internal Server Error', 500);
  }
}

/** Take a cheer back. */
export async function DELETE(_request: Request, { params }: Params) {
  try {
    const userId = await getUserId();
    if (!userId) return errorResponse('Unauthorized', 401);
    const { sessionId } = await params;
    if (!idSchema.safeParse(sessionId).success) return errorResponse('Workout not found', 404);
    await unreact(userId, sessionId);
    return successResponse({ kind: null });
  } catch (error) {
    console.error('Removing a reaction failed:', error);
    return errorResponse('Internal Server Error', 500);
  }
}
