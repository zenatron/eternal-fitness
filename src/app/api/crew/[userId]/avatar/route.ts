import { NextResponse } from 'next/server';
import { eq } from 'drizzle-orm';
import { getUserId } from '@/lib/auth';
import { db } from '@/lib/db';
import { users } from '@/lib/db/schema';
import { errorResponse } from '@/lib/api/response';

/**
 * Someone's uploaded picture, for the Crew screen. Signed-in people only: the
 * crew is everyone on this server, and they already see each other's names.
 */
export async function GET(_request: Request, { params }: { params: Promise<{ userId: string }> }) {
  try {
    if (!(await getUserId())) return errorResponse('Unauthorized', 401);

    const { userId } = await params;
    const [row] = await db
      .select({ avatarData: users.avatarData, avatarUpdatedAt: users.avatarUpdatedAt })
      .from(users)
      .where(eq(users.id, userId));
    if (!row?.avatarData) return errorResponse('No picture', 404);

    const bytes = Buffer.from(row.avatarData.split(',')[1] ?? '', 'base64');
    return new NextResponse(new Uint8Array(bytes), {
      headers: {
        'Content-Type': 'image/webp',
        'Content-Length': String(bytes.length),
        // The URL carries the upload time, so a new picture has a new URL.
        'Cache-Control': 'private, max-age=86400',
        ETag: `"${row.avatarUpdatedAt?.getTime() ?? 0}"`,
      },
    });
  } catch (error) {
    console.error('Crew avatar failed:', error);
    return errorResponse('Could not load that picture', 500);
  }
}
