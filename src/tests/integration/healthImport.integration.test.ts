/** Watch cardio added as sessions, against a real database. Needs TEST_DATABASE_URL. */
import { afterAll, beforeAll, describe, expect, test } from 'bun:test';
import { eq } from 'drizzle-orm';

const { db } = await import('@/lib/db');
const { users, userStats, workoutSessions, setEntries } = await import('@/lib/db/schema');
const { importHealthWorkouts, exerciseFor } = await import('@/lib/workout/healthImport');

const RUN = !!process.env.TEST_DATABASE_URL;
const USER = 'it-health-import';

const end = new Date(Date.now() - 2 * 3600_000);
const run = {
  workoutId: 'RUN-1', activity: 'running' as const, indoor: false, name: 'Outdoor Run',
  start: new Date(end.getTime() - 30 * 60_000).toISOString(), end: end.toISOString(),
  duration: 1740, distance: 5020, source: 'Apple Watch', activeCalories: 410, avgHeartRate: 152, maxHeartRate: 178,
};

describe.skipIf(!RUN)('health import (integration)', () => {
  beforeAll(async () => {
    await db.delete(users).where(eq(users.id, USER));
    await db.insert(users).values({ id: USER, email: `${USER}@example.com`, timeZone: 'UTC' });
  });
  afterAll(async () => { await db.delete(users).where(eq(users.id, USER)); });

  test('maps each kind of workout to a library exercise', () => {
    expect(exerciseFor({ activity: 'running', indoor: true })).toBe('Treadmill Running');
    expect(exerciseFor({ activity: 'running', indoor: false })).toBe('Outdoor Running');
    expect(exerciseFor({ activity: 'walking' })).toBe('Walking');
  });

  test('a run becomes a cardio session with its distance, time and calories', async () => {
    const [r] = await importHealthWorkouts(db, USER, [run]);
    expect(r.status).toBe('imported');
    const [s] = await db.select().from(workoutSessions).where(eq(workoutSessions.userId, USER));
    expect(s.healthWorkoutId).toBe('RUN-1');
    expect(s.duration).toBe(1740);
    expect(s.activeCalories).toBe(410);
    expect(s.completedAt?.getTime()).toBe(end.getTime());
    const perf = Object.values(s.performanceData!.performance)[0];
    expect(perf.exerciseKey).toBe('Outdoor Running');
    expect(perf.sets[0].actualDistance).toBe(5020);
    const rows = await db.select().from(setEntries).where(eq(setEntries.sessionId, s.id));
    expect(rows.length).toBe(1);
  });

  test('it counts: totals, streak and a distance record', async () => {
    const [stats] = await db.select().from(userStats).where(eq(userStats.userId, USER));
    expect(stats.totalWorkouts).toBe(1);
    expect(stats.currentStreak).toBeGreaterThanOrEqual(1);
    const prs = stats.personalRecords as Record<string, { maxDistance?: { value: number } }>;
    expect(prs['Outdoor Running']?.maxDistance?.value).toBe(5020);
  });

  test('sending the same run again changes nothing', async () => {
    const [r] = await importHealthWorkouts(db, USER, [run]);
    expect(r.status).toBe('exists');
    const all = await db.select().from(workoutSessions).where(eq(workoutSessions.userId, USER));
    expect(all.length).toBe(1);
  });

  test('a workout stamped in the future is refused', async () => {
    const later = new Date(Date.now() + 3600_000).toISOString();
    const [r] = await importHealthWorkouts(db, USER, [{ ...run, workoutId: 'RUN-F', start: later, end: later }]);
    expect(r.status).toBe('invalid');
  });
});
