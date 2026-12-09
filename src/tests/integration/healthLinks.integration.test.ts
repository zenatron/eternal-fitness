/** Linking Apple Health workouts to sessions, against a real database. Needs TEST_DATABASE_URL. */
import { afterAll, beforeAll, describe, expect, test } from 'bun:test';
import { eq } from 'drizzle-orm';

const { db } = await import('@/lib/db');
const { users, workoutSessions } = await import('@/lib/db/schema');
const { applyHealthLinks, clearHealthLink } = await import('@/lib/workout/healthLinks');

const RUN = !!process.env.TEST_DATABASE_URL;
const USER = 'it-health-links';
const OTHER = 'it-health-links-other';

describe.skipIf(!RUN)('health links (integration)', () => {
  let a = '', b = '', foreign = '';

  beforeAll(async () => {
    for (const id of [USER, OTHER]) {
      await db.delete(users).where(eq(users.id, id));
      await db.insert(users).values({ id, email: `${id}@example.com` });
    }
    const now = new Date();
    [{ id: a }, { id: b }] = await db.insert(workoutSessions)
      .values([{ userId: USER, completedAt: now }, { userId: USER, completedAt: now }])
      .returning({ id: workoutSessions.id });
    [{ id: foreign }] = await db.insert(workoutSessions)
      .values({ userId: OTHER, completedAt: now }).returning({ id: workoutSessions.id });
  });

  afterAll(async () => {
    for (const id of [USER, OTHER]) await db.delete(users).where(eq(users.id, id));
  });

  test('links a Watch workout and stores its calories', async () => {
    const [r] = await applyHealthLinks(db, USER, [
      { sessionId: a, workoutId: 'W1', source: 'Apple Watch', activeCalories: 312, avgHeartRate: 121, maxHeartRate: 164 },
    ]);
    expect(r.status).toBe('linked');
    const [row] = await db.select().from(workoutSessions).where(eq(workoutSessions.id, a));
    expect(row.healthWorkoutId).toBe('W1');
    expect(row.activeCalories).toBe(312);
    expect(row.healthSource).toBe('Apple Watch');
  });

  test("keeps a cardio workout's distance, climb and cadence", async () => {
    await applyHealthLinks(db, USER, [{
      sessionId: a, workoutId: 'W1', activeCalories: 312,
      metrics: { activity: 'outdoorRun', distance: 5020, elevationGain: 42, avgCadence: 168, avgPower: null, hasRoute: true },
    }]);
    const [row] = await db.select().from(workoutSessions).where(eq(workoutSessions.id, a));
    expect(row.healthMetrics).toEqual({ activity: 'outdoorRun', distance: 5020, elevationGain: 42, avgCadence: 168, hasRoute: true });
  });

  test('one Health workout never lands on two sessions', async () => {
    const [r] = await applyHealthLinks(db, USER, [{ sessionId: b, workoutId: 'W1' }]);
    expect(r).toEqual({ sessionId: b, status: 'conflict', linkedTo: a });
  });

  test('relinking the same pair is a no-op, not a conflict', async () => {
    const [r] = await applyHealthLinks(db, USER, [{ sessionId: a, workoutId: 'W1', activeCalories: 300 }]);
    expect(r.status).toBe('linked');
    // A strength link carries no cardio.
    const [row] = await db.select().from(workoutSessions).where(eq(workoutSessions.id, a));
    expect(row.healthMetrics).toBeNull();
  });

  test('a session moved to another workout frees the first', async () => {
    await applyHealthLinks(db, USER, [{ sessionId: a, workoutId: 'W2' }]);
    const [r] = await applyHealthLinks(db, USER, [{ sessionId: b, workoutId: 'W1' }]);
    expect(r.status).toBe('linked');
  });

  test("someone else's session is not found", async () => {
    const [r] = await applyHealthLinks(db, USER, [{ sessionId: foreign, workoutId: 'W9' }]);
    expect(r.status).toBe('notFound');
  });

  test('unlinking clears the calories', async () => {
    expect(await clearHealthLink(db, USER, b)).toBe(true);
    const [row] = await db.select().from(workoutSessions).where(eq(workoutSessions.id, b));
    expect(row.healthWorkoutId).toBeNull();
    expect(row.activeCalories).toBeNull();
  });
});
