/** The nudge job against a real database, with delivery stubbed. Needs TEST_DATABASE_URL. */
import { afterAll, beforeAll, describe, expect, mock, test } from 'bun:test';
import { eq } from 'drizzle-orm';

const sent: { userId: string; body: string }[] = [];
mock.module('@/lib/push', () => ({
  isPushConfigured: () => true,
  sendPushToUser: async (userId: string, payload: { body: string }) => {
    sent.push({ userId, body: payload.body });
    return { sent: 1, failed: 0, pruned: 0 };
  },
}));

const { db } = await import('@/lib/db');
const { pushSubscriptions, users, userStats, workoutSessions } = await import('@/lib/db/schema');
const { runForgeNudges } = await import('@/lib/workout/forgeNudge');
const { computeStreakFromDates } = await import('@/lib/workout/completion');

const RUN = !!process.env.TEST_DATABASE_URL;
const USER = 'it-forge-nudge';
const QUIET = 'it-forge-nudge-nopush';
const H = 3_600_000;

describe.skipIf(!RUN)('forge nudges (integration)', () => {
  // Noon UTC is daytime in UTC, the zone these users get.
  const last = new Date(Date.UTC(2026, 7, 10, 12));
  const history = [0, 48, 96].map(h => new Date(last.getTime() - h * H));
  const coolsAt = computeStreakFromDates(history, 'UTC', 0, last).coolsAt!;
  // Some daytime UTC moment within five hours of cooling.
  const now = [5, 4, 3, 2, 1].map(h => new Date(coolsAt.getTime() - h * H)).find(d => d.getUTCHours() >= 7 && d.getUTCHours() < 22)!;

  beforeAll(async () => {
    for (const id of [USER, QUIET]) {
      await db.delete(userStats).where(eq(userStats.userId, id));
      await db.delete(users).where(eq(users.id, id));
      await db.insert(users).values({ id, email: `${id}@example.com`, timeZone: 'UTC' });
      await db.insert(userStats).values({ userId: id, lastWorkoutAt: last });
      for (const completedAt of history) await db.insert(workoutSessions).values({ userId: id, completedAt });
    }
    await db.insert(pushSubscriptions).values({ userId: USER, endpoint: `https://push.example/${USER}`, p256dh: 'x', auth: 'y' });
  });
  afterAll(async () => {
    for (const id of [USER, QUIET]) {
      await db.delete(userStats).where(eq(userStats.userId, id));
      await db.delete(users).where(eq(users.id, id));
    }
  });

  test('warns once, and only people it can reach', async () => {
    expect(now).toBeDefined();
    expect(await runForgeNudges(now)).toBe(1);
    expect(sent.map(s => s.userId)).toEqual([USER]);

    const [stats] = await db.select({ f: userStats.forgeNudgedFor }).from(userStats).where(eq(userStats.userId, USER));
    expect(stats.f?.getTime()).toBe(coolsAt.getTime());

    expect(await runForgeNudges(new Date(now.getTime() + 30 * 60_000))).toBe(0);
    expect(sent).toHaveLength(1);
  });
});
