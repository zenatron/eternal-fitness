import { NextRequest } from 'next/server';
import { eq } from 'drizzle-orm';
import { z } from 'zod';
import { currentDevice } from '@/lib/auth';
import { db } from '@/lib/db';
import { apnsRegistrations } from '@/lib/db/schema';
import { isApnsConfigured } from '@/lib/apns';
import { errorResponse, successResponse } from '@/lib/api/response';

const schema = z.object({
  token: z.string().regex(/^[0-9a-f]{32,200}$/i),
  environment: z.enum(['sandbox', 'production']),
});

/**
 * The iOS app's push token, stored against the install making the call. Only
 * device-token requests can register: a browser session has no install row
 * for the registration to belong to.
 */
export async function POST(request: NextRequest) {
  try {
    const device = await currentDevice();
    if (!device) return errorResponse('Unauthorized', 401);

    const parsed = schema.safeParse(await request.json().catch(() => null));
    if (!parsed.success) return errorResponse('Invalid push token', 400, parsed.error.errors);
    const { token, environment } = parsed.data;

    await db
      .insert(apnsRegistrations)
      .values({ deviceId: device.deviceId, userId: device.userId, token: token.toLowerCase(), environment })
      .onConflictDoUpdate({ target: apnsRegistrations.deviceId, set: { token: token.toLowerCase(), environment } });

    // Registered either way; the flag tells the app whether anything will arrive.
    return successResponse({ registered: true, deliverable: isApnsConfigured() });
  } catch (error) {
    console.error('APNs registration failed:', error);
    return errorResponse('Failed to register for notifications', 500);
  }
}

/** Stops notifications to this install (the person turned them off). */
export async function DELETE() {
  try {
    const device = await currentDevice();
    if (!device) return errorResponse('Unauthorized', 401);
    await db.delete(apnsRegistrations).where(eq(apnsRegistrations.deviceId, device.deviceId));
    return successResponse({ registered: false });
  } catch (error) {
    console.error('APNs unregistration failed:', error);
    return errorResponse('Failed to unregister', 500);
  }
}
