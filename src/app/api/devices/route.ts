import { desc, eq } from 'drizzle-orm';
import { currentDevice, getUserId } from '@/lib/auth';
import { db } from '@/lib/db';
import { deviceTokens } from '@/lib/db/schema';
import { errorResponse, successResponse } from '@/lib/api/response';

export const dynamic = 'force-dynamic';

/** The app installs signed in to this account, for Profile › Devices. */
export async function GET() {
  try {
    const userId = await getUserId();
    if (!userId) return errorResponse('Unauthorized', 401);
    const current = await currentDevice();

    const rows = await db
      .select({
        id: deviceTokens.id,
        name: deviceTokens.name,
        createdAt: deviceTokens.createdAt,
        lastUsedAt: deviceTokens.lastUsedAt,
      })
      .from(deviceTokens)
      .where(eq(deviceTokens.userId, userId))
      .orderBy(desc(deviceTokens.lastUsedAt));

    return successResponse({
      devices: rows.map(r => ({ ...r, current: r.id === current?.deviceId })),
    });
  } catch (error) {
    console.error('Failed to list devices:', error);
    return errorResponse('Failed to list devices', 500);
  }
}
