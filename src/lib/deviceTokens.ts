import { createHash, randomBytes } from 'node:crypto';
import { eq } from 'drizzle-orm';
import { db } from '@/lib/db';
import { deviceTokens } from '@/lib/db/schema';

/**
 * Bearer tokens for the iOS app, one per install. See schema › deviceTokens.
 *
 * Node only. The middleware imports lib/authConfig, never this.
 */
export const TOKEN_PREFIX = 'eft_';
const TOKEN_PATTERN = /^eft_[A-Za-z0-9_-]{43}$/;

/** lastUsedAt is for the devices list, not auditing: once an hour is plenty. */
const TOUCH_INTERVAL_MS = 60 * 60 * 1000;

/**
 * A phone that hasn't called in this long is signed out. Any use renews it, so
 * only a lost, sold or forgotten one gets here.
 */
export const IDLE_LIMIT_MS = 180 * 24 * 60 * 60 * 1000;

export function hashToken(token: string): string {
  return createHash('sha256').update(token).digest('hex');
}

export function looksLikeDeviceToken(value: string | null | undefined): value is string {
  return !!value && TOKEN_PATTERN.test(value);
}

export function bearerFrom(header: string | null | undefined): string | null {
  const match = header?.match(/^Bearer\s+(\S+)$/i);
  return match && looksLikeDeviceToken(match[1]) ? match[1] : null;
}

/** Creates a token for `userId` and returns the raw value, shown only once. */
export async function issueDeviceToken(userId: string, name: string): Promise<string> {
  const token = TOKEN_PREFIX + randomBytes(32).toString('base64url');
  await db.insert(deviceTokens).values({
    userId,
    tokenHash: hashToken(token),
    name: cleanDeviceName(name),
    lastUsedAt: new Date(),
  });
  return token;
}

export interface DeviceIdentity { userId: string; deviceId: string }

export async function deviceFromToken(token: string): Promise<DeviceIdentity | null> {
  if (!looksLikeDeviceToken(token)) return null;
  const [row] = await db
    .select({ id: deviceTokens.id, userId: deviceTokens.userId, lastUsedAt: deviceTokens.lastUsedAt, createdAt: deviceTokens.createdAt })
    .from(deviceTokens)
    .where(eq(deviceTokens.tokenHash, hashToken(token)));
  if (!row) return null;

  if (Date.now() - (row.lastUsedAt ?? row.createdAt).getTime() > IDLE_LIMIT_MS) {
    // Takes its notification registration with it.
    await db.delete(deviceTokens).where(eq(deviceTokens.id, row.id));
    return null;
  }

  if (!row.lastUsedAt || Date.now() - row.lastUsedAt.getTime() > TOUCH_INTERVAL_MS) {
    // Best effort; a failed touch must not fail the request.
    db.update(deviceTokens).set({ lastUsedAt: new Date() }).where(eq(deviceTokens.id, row.id))
      .catch((error) => console.error('Could not update device lastUsedAt:', error));
  }
  return { userId: row.userId, deviceId: row.id };
}

export function cleanDeviceName(name: string | null | undefined): string {
  const cleaned = (name ?? '').replace(/[\u0000-\u001f\u007f]/g, '').trim().slice(0, 80);
  return cleaned || 'iPhone';
}
