/**
 * "Last time" and per-exercise history, read from set_entries.
 * Needs TEST_DATABASE_URL; skips without it.
 */
import { afterAll, beforeAll, describe, expect, mock, test } from 'bun:test';
import { eq } from 'drizzle-orm';

const USER = 'it-exercise-readers';
mock.module('@/lib/auth', () => ({ getUserId: async () => USER, auth: async () => null }));

const { db } = await import('@/lib/db');
const { users, workoutSessions } = await import('@/lib/db/schema');
const { syncSetEntries } = await import('@/lib/workout/setEntries');
const lastPerformance = (await import('@/app/api/exercise/last-performance/route')).GET;
const history = (await import('@/app/api/exercise/[exerciseId]/history/route')).GET;

const RUN = !!process.env.TEST_DATABASE_URL;
const DAY = 86_400_000;

describe.skipIf(!RUN)('exercise readers (integration)', () => {
  async function session(daysAgo: number, lifts: Record<string, number[]>) {
    const performance = Object.fromEntries(Object.entries(lifts).map(([key, weights], i) => [`ex-${i}`, {
      exerciseKey: key, totalVolume: 0,
      sets: weights.map((w, j) => ({ setId: `s-${j}`, actualReps: 5, actualWeight: w, completed: true })),
    }]));
    const [s] = await db.insert(workoutSessions).values({
      userId: USER, completedAt: new Date(Date.now() - daysAgo * DAY),
      performanceData: { performance, metrics: {} } as never,
    }).returning();
    await db.transaction(tx => syncSetEntries(tx, s.id));
  }

  beforeAll(async () => {
    await db.delete(users).where(eq(users.id, USER));
    await db.insert(users).values({ id: USER, email: `${USER}@example.com` });
    await session(60, { squat: [100, 100], deadlift: [140] });
    // Forty sessions of only bench since: the old 30-session scan lost squat.
    for (let d = 40; d >= 1; d--) await session(d, { 'bench press': [60 + d] });
    await session(0, { squat: [110, 115, 120] });
  });
  afterAll(async () => {
    await db.delete(users).where(eq(users.id, USER));
  });

  const json = async (res: Response) => (await res.json()).data;

  test('last time is the most recent session per exercise, however long ago', async () => {
    const res = await lastPerformance({ nextUrl: new URL('http://x/?keys=squat,deadlift') } as never);
    const { performances } = await json(res);
    expect(performances.squat.sets.map((s: { weight: number }) => s.weight)).toEqual([110, 115, 120]);
    expect(performances.squat.bestWeight).toBe(120);
    expect(performances.deadlift.sets).toHaveLength(1);
  });

  test('history has one point per session, oldest first', async () => {
    const res = await history(
      { nextUrl: new URL('http://x/?limit=500') } as never,
      { params: Promise.resolve({ exerciseId: 'squat' }) },
    );
    const body = await json(res);
    expect(body.history.map((h: { sets: number }) => h.sets)).toEqual([2, 3]);
    expect(body.history[1].heaviest).toBe(120);
    expect(body.truncated).toBe(false);
  });
});
