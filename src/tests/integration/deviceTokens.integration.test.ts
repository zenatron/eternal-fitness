/** Issue, look up and revoke device tokens. Needs TEST_DATABASE_URL. */
import { afterAll, beforeAll, describe, expect, test } from 'bun:test';
import { eq } from 'drizzle-orm';
import { db } from '@/lib/db';
import { deviceTokens, users } from '@/lib/db/schema';
import { IDLE_LIMIT_MS, deviceFromToken, hashToken, issueDeviceToken } from '@/lib/deviceTokens';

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

  test('a phone unused for six months is signed out; any use keeps it in', async () => {
    const token = await issueDeviceToken(USER, 'Drawer iPhone');
    const mine = eq(deviceTokens.tokenHash, hashToken(token));
    await db.update(deviceTokens).set({ lastUsedAt: new Date(Date.now() - IDLE_LIMIT_MS + 60_000) }).where(mine);
    expect(await deviceFromToken(token)).not.toBeNull();

    // Let the touch from that call land before ageing it again.
    await Bun.sleep(200);
    await db.update(deviceTokens).set({ lastUsedAt: new Date(Date.now() - IDLE_LIMIT_MS - 60_000) }).where(mine);
    expect(await deviceFromToken(token)).toBeNull();
    expect(await db.select().from(deviceTokens).where(mine)).toHaveLength(0);
  });

  test('tokens go with the account', async () => {
    const token = await issueDeviceToken(USER, 'Spare');
    await db.delete(users).where(eq(users.id, USER));
    expect(await deviceFromToken(token)).toBeNull();
    await db.insert(users).values({ id: USER, email: `${USER}@example.com` });
  });
});
