/**
 * POST /api/session/active/complete with the finishing device's snapshot.
 * Needs TEST_DATABASE_URL; skips without it.
 */
import { afterAll, beforeAll, describe, expect, mock, test } from 'bun:test';
import { eq } from 'drizzle-orm';

const USER = 'it-complete-snapshot';
mock.module('@/lib/auth', () => ({ getUserId: async () => USER, auth: async () => null }));

const { db } = await import('@/lib/db');
const { activeWorkouts, monthlyStats, users, userStats, workoutSessions } = await import('@/lib/db/schema');
const { POST } = await import('@/app/api/session/active/complete/route');

const RUN = !!process.env.TEST_DATABASE_URL;

const template = {
  metadata: { name: 'Push', workoutType: 'strength' },
  exercises: [{ id: 'ex-1', exerciseKey: 'Bench Press', name: 'Bench Press', sets: [{ id: 's-1', type: 'standard' }] }],
};
const snapshot = (startedAt: string) => ({
  templateId: 'adhoc',
  templateName: 'Thursday evening',
  startedAt,
  originalTemplate: template,
  performance: {
    'ex-1': { exerciseKey: 'Bench Press', sets: [{ setId: 's-1', actualWeight: 100, actualReps: 5, completed: true }], totalVolume: 0 },
  },
  accumulatedSeconds: 1800,
});

const complete = (body: unknown, key: string) =>
  POST(new Request('http://x/api/session/active/complete', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'Idempotency-Key': key },
    body: JSON.stringify(body),
  }) as never);

describe.skipIf(!RUN)('completion from a snapshot (integration)', () => {
  async function reset() {
    await db.delete(workoutSessions).where(eq(workoutSessions.userId, USER));
    await db.delete(monthlyStats).where(eq(monthlyStats.userId, USER));
    await db.delete(userStats).where(eq(userStats.userId, USER));
    await db.delete(users).where(eq(users.id, USER));
  }
  beforeAll(async () => {
    await reset();
    await db.insert(users).values({ id: USER, email: `${USER}@example.com` });
  });
  afterAll(reset);

  const count = async () =>
    (await db.select({ id: workoutSessions.id }).from(workoutSessions).where(eq(workoutSessions.userId, USER))).length;

  test('saves the workout when the server holds no active session', async () => {
    const res = await complete({ duration: 1800, snapshot: snapshot('2026-12-01T18:00:00.000Z') }, 'complete:adhoc:1');
    expect(res.status).toBe(200);
    const json = await res.json();
    expect(json.data.session.id).toBeString();
    expect(json.data.workoutXP).toBeGreaterThan(0);
    expect(await count()).toBe(1);
  });

  test('a repeat with the same key replays instead of saving twice', async () => {
    const res = await complete({ duration: 1800, snapshot: snapshot('2026-12-01T18:00:00.000Z') }, 'complete:adhoc:1');
    expect(res.status).toBe(200);
    const json = await res.json();
    expect(json.data.deduplicated).toBe(true);
    expect(json.data.session.id).toBeString();
    expect(await count()).toBe(1);
  });

  test('a different workout running on the server survives', async () => {
    const other = { templateId: 'adhoc', templateName: 'Other', originalTemplate: template, performance: {}, version: 3 };
    await db.insert(activeWorkouts).values({
      userId: USER, templateId: 'adhoc', data: other as never,
      startedAt: new Date('2026-12-03T09:00:00Z'), version: 3,
    });

    const res = await complete({ duration: 900, snapshot: snapshot('2026-12-02T18:00:00.000Z') }, 'complete:adhoc:2');
    expect(res.status).toBe(200);
    const [stored] = await db.select({ data: activeWorkouts.data }).from(activeWorkouts).where(eq(activeWorkouts.userId, USER));
    expect(stored.data.templateName).toBe('Other');
    expect(await count()).toBe(2);
  });

  test('nothing stored and no snapshot is a 409 with a reason', async () => {
    await db.delete(activeWorkouts).where(eq(activeWorkouts.userId, USER));
    const res = await complete({ duration: 60 }, 'complete:adhoc:3');
    expect(res.status).toBe(409);
    expect((await res.json()).error.details.code).toBe('no_active_session');
  });
});
