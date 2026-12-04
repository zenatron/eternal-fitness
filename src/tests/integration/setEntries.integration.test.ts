/**
 * set_entries follow their session: written at completion, rewritten on
 * edit, gone with it. Needs TEST_DATABASE_URL; skips without it.
 */
import { afterAll, beforeAll, describe, expect, test } from 'bun:test';
import { eq } from 'drizzle-orm';
import { db } from '@/lib/db';
import { setEntries, users, workoutSessions } from '@/lib/db/schema';
import { syncSetEntries } from '@/lib/workout/setEntries';

const RUN = !!process.env.TEST_DATABASE_URL;

describe.skipIf(!RUN)('set_entries (integration)', () => {
  const USER = 'it-set-entries';
  const perf = (weights: number[]) => ({
    performance: {
      'exercise-1': {
        exerciseKey: 'squat', totalVolume: 0,
        sets: weights.map((w, i) => ({ setId: `set-${i}`, actualReps: 5, actualWeight: w, completed: true, skipped: false })),
      },
    },
    metrics: {},
  });

  beforeAll(async () => {
    await db.delete(users).where(eq(users.id, USER));
    await db.insert(users).values({ id: USER, email: `${USER}@example.com` });
  });
  afterAll(async () => {
    await db.delete(users).where(eq(users.id, USER));
  });

  const rowsFor = (sessionId: string) =>
    db.select().from(setEntries).where(eq(setEntries.sessionId, sessionId));

  test('written for a completed session, rewritten on edit, removed with it', async () => {
    const [s] = await db.insert(workoutSessions).values({
      userId: USER, completedAt: new Date(), performanceData: perf([100, 105]) as never,
    }).returning();

    await db.transaction(tx => syncSetEntries(tx, s.id));
    expect((await rowsFor(s.id)).map(r => r.weight)).toEqual([100, 105]);

    await db.update(workoutSessions).set({ performanceData: perf([110]) as never }).where(eq(workoutSessions.id, s.id));
    await db.transaction(tx => syncSetEntries(tx, s.id));
    expect((await rowsFor(s.id)).map(r => r.weight)).toEqual([110]);

    await db.delete(workoutSessions).where(eq(workoutSessions.id, s.id));
    expect(await rowsFor(s.id)).toHaveLength(0);
  });

  test('a scheduled session has none', async () => {
    const [s] = await db.insert(workoutSessions).values({
      userId: USER, scheduledAt: new Date(), performanceData: perf([100]) as never,
    }).returning();
    expect(await db.transaction(tx => syncSetEntries(tx, s.id))).toBe(0);
  });
});
