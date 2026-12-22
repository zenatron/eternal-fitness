import { eq } from 'drizzle-orm';
import { getUserId } from '@/lib/auth';
import { db } from '@/lib/db';
import { users } from '@/lib/db/schema';
import { errorResponse, successResponse } from '@/lib/api/response';
import { trainingSetupSchema } from '@/lib/validation/trainingSetup';

/** Gyms and favourite exercises; null until a phone has sent some. */
export async function GET() {
  try {
    const userId = await getUserId();
    if (!userId) return errorResponse('Unauthorized', 401);
    const [row] = await db.select({ setup: users.trainingSetup }).from(users).where(eq(users.id, userId));
    return successResponse({ setup: row?.setup ?? null });
  } catch (error) {
    console.error('Loading the training setup failed:', error);
    return errorResponse('Internal Server Error', 500);
  }
}

export async function PUT(request: Request) {
  try {
    const userId = await getUserId();
    if (!userId) return errorResponse('Unauthorized', 401);
    const parsed = trainingSetupSchema.safeParse(await request.json().catch(() => null));
    if (!parsed.success) return errorResponse('Invalid gyms or favorites', 400, parsed.error.flatten());
    await db.update(users).set({ trainingSetup: parsed.data }).where(eq(users.id, userId));
    return successResponse({ setup: parsed.data });
  } catch (error) {
    console.error('Saving the training setup failed:', error);
    return errorResponse('Internal Server Error', 500);
  }
}
