/**
 * Completion rewards commit with the session (see lib/workout/rewards.ts).
 * Needs TEST_DATABASE_URL, like completion.integration.test.ts; skips without it.
 */
import { afterAll, beforeAll, describe, expect, test } from 'bun:test';
import { eq } from 'drizzle-orm';
import { db } from '@/lib/db';
import { idempotencyKeys, monthlyStats, users, userStats, workoutSessions } from '@/lib/db/schema';
import { grantCompletionRewards } from '@/lib/workout/rewards';
import { claimIdempotencyKey, recordIdempotentResponse } from '@/lib/idempotency';
import { calculateWorkoutXP } from '@/lib/xp';

const RUN = !!process.env.TEST_DATABASE_URL;

describe.skipIf(!RUN)('completion rewards (integration)', () => {
  const WITH_STATS = 'it-rewards-a';
  const NO_STATS = 'it-rewards-b';

  async function reset(id: string) {
    await db.delete(monthlyStats).where(eq(monthlyStats.userId, id));
    await db.delete(userStats).where(eq(userStats.userId, id));
    await db.delete(users).where(eq(users.id, id));
  }

  beforeAll(async () => {
    for (const id of [WITH_STATS, NO_STATS]) {
      await reset(id);
      await db.insert(users).values({ id, email: `${id}@example.com`, name: id });
    }
    await db.insert(userStats).values({ userId: WITH_STATS });
  });

  afterAll(async () => {
    await reset(WITH_STATS);
    await reset(NO_STATS);
  });

  const points = async (id: string) =>
    (await db.select({ points: users.points }).from(users).where(eq(users.id, id)))[0].points;

  test('XP, its stored award and the idempotency response commit with the session', async () => {
    const before = await points(WITH_STATS);
    const sessionId = await db.transaction(async (tx) => {
      await claimIdempotencyKey(tx, WITH_STATS, 'k-1', 'test');
      const [s] = await tx.insert(workoutSessions)
        .values({ userId: WITH_STATS, completedAt: new Date(), totalSets: 6 }).returning();
      const rewards = await grantCompletionRewards(tx, {
        userId: WITH_STATS, sessionId: s.id, performance: {}, template: null,
        completedAt: new Date(), completedSets: 6,
      });
      await recordIdempotentResponse(WITH_STATS, 'k-1', 'test', { workoutXP: rewards.workoutXP }, tx);
      return s.id;
    });

    const xp = calculateWorkoutXP({ records: 0, completedSets: 6 });
    expect(await points(WITH_STATS)).toBe(before + xp);
    const [row] = await db.select({ xp: workoutSessions.xpAwarded }).from(workoutSessions).where(eq(workoutSessions.id, sessionId));
    expect(row.xp).toBe(xp);
    const [key] = await db.select().from(idempotencyKeys).where(eq(idempotencyKeys.key, 'k-1'));
    expect(key.response).toEqual({ workoutXP: xp });
  });

  test('a rolled-back completion takes its XP with it', async () => {
    const before = await points(WITH_STATS);
    await expect(db.transaction(async (tx) => {
      const [s] = await tx.insert(workoutSessions)
        .values({ userId: WITH_STATS, completedAt: new Date(), totalSets: 3 }).returning();
      await grantCompletionRewards(tx, {
        userId: WITH_STATS, sessionId: s.id, performance: {}, template: null,
        completedAt: new Date(), completedSets: 3,
      });
      throw new Error('crash after rewards');
    })).rejects.toThrow('crash after rewards');
    expect(await points(WITH_STATS)).toBe(before);
  });

  test('a failed achievement step rolls back alone and is reported as nothing earned', async () => {
    // No userStats row: applyAchievements throws inside its savepoint.
    const before = await points(NO_STATS);
    const rewards = await db.transaction(async (tx) => {
      const [s] = await tx.insert(workoutSessions)
        .values({ userId: NO_STATS, completedAt: new Date(), totalSets: 2 }).returning();
      return grantCompletionRewards(tx, {
        userId: NO_STATS, sessionId: s.id, performance: {}, template: null,
        completedAt: new Date(), completedSets: 2,
      });
    });
    expect(rewards.achievements.newAchievements).toEqual([]);
    expect(rewards.achievements.pointsAwarded).toBe(0);
    expect(rewards.workoutXP).toBe(calculateWorkoutXP({ records: 0, completedSets: 2 }));
    expect(await points(NO_STATS)).toBe(before + rewards.workoutXP);
  });
});
