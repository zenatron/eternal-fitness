import { and, eq } from 'drizzle-orm';
import { currentDevice, getUserId } from '@/lib/auth';
import { db } from '@/lib/db';
import { deviceTokens } from '@/lib/db/schema';
import { errorResponse, successResponse } from '@/lib/api/response';

/**
 * Signs one install out. `current` means the device making the request, which
 * is how the app signs itself out without knowing its own row id.
 */
export async function DELETE(_request: Request, { params }: { params: Promise<{ deviceId: string }> }) {
  try {
    const userId = await getUserId();
    if (!userId) return errorResponse('Unauthorized', 401);

    const { deviceId } = await params;
    const id = deviceId === 'current' ? (await currentDevice())?.deviceId : deviceId;
    if (!id || !/^[0-9a-f-]{36}$/i.test(id)) return errorResponse('Device not found', 404);

    const removed = await db
      .delete(deviceTokens)
      .where(and(eq(deviceTokens.id, id), eq(deviceTokens.userId, userId)))
      .returning({ id: deviceTokens.id });
    if (removed.length === 0) return errorResponse('Device not found', 404);

    return successResponse({ revoked: id });
  } catch (error) {
    console.error('Failed to revoke device:', error);
    return errorResponse('Failed to revoke device', 500);
  }
}
