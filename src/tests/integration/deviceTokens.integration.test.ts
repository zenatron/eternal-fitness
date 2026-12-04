/** Issue, look up and revoke device tokens. Needs TEST_DATABASE_URL. */
import { afterAll, beforeAll, describe, expect, test } from 'bun:test';
import { eq } from 'drizzle-orm';
import { db } from '@/lib/db';
import { deviceTokens, users } from '@/lib/db/schema';
import { deviceFromToken, hashToken, issueDeviceToken } from '@/lib/deviceTokens';

const RUN = !!process.env.TEST_DATABASE_URL;

describe.skipIf(!RUN)('device tokens (integration)', () => {
  const USER = 'it-device-tokens';
  beforeAll(async () => {
    await db.delete(users).where(eq(users.id, USER));
    await db.insert(users).values({ id: USER, email: `${USER}@example.com` });
  });
  afterAll(async () => {
    await db.delete(users).where(eq(users.id, USER));
  });

  test('a token identifies its user until its row is deleted', async () => {
    const token = await issueDeviceToken(USER, 'Test iPhone');
    const [row] = await db.select().from(deviceTokens).where(eq(deviceTokens.tokenHash, hashToken(token)));
    expect(row.name).toBe('Test iPhone');

    expect(await deviceFromToken(token)).toEqual({ userId: USER, deviceId: row.id });

    await db.delete(deviceTokens).where(eq(deviceTokens.id, row.id));
    expect(await deviceFromToken(token)).toBeNull();
  });

  test('tokens go with the account', async () => {
    const token = await issueDeviceToken(USER, 'Spare');
    await db.delete(users).where(eq(users.id, USER));
    expect(await deviceFromToken(token)).toBeNull();
    await db.insert(users).values({ id: USER, email: `${USER}@example.com` });
  });
});
