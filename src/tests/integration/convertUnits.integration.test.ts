/** Switching units converts everything stored in them. Needs TEST_DATABASE_URL; skips without it. */
import { afterAll, beforeEach, describe, expect, mock, test } from 'bun:test';
import { eq } from 'drizzle-orm';

const USER = 'it-convert-units';
let signedIn: { user: { id: string; image?: string } } | null = null;
mock.module('@/lib/auth', () => ({ getUserId: async () => USER, auth: async () => signedIn }));

const { db } = await import('@/lib/db');
const { activeWorkouts, monthlyStats, setEntries, userStats, users, workoutSessions, workoutTemplates } = await import('@/lib/db/schema');
const profile = await import('@/app/api/profile/route');
const { POST: complete } = await import('@/app/api/session/active/complete/route');

const RUN = !!process.env.TEST_DATABASE_URL;
const req = (body: unknown, headers = {}) =>
  new Request('http://x/api', { method: 'POST', headers: { 'Content-Type': 'application/json', ...headers }, body: JSON.stringify(body) }) as never;

const template = {
  metadata: { name: 'Push' },
  exercises: [{ id: 'e', exerciseKey: 'Bench Press', name: 'Bench Press', sets: [{ id: 's', type: 'standard', targetWeight: 135 }] }],
};
const finish = (key: string, startedAt: string, weight: number, extra = {}) =>
  complete(req({
    duration: 600,
    snapshot: {
      templateId: 'adhoc', templateName: 'Push', startedAt, originalTemplate: template,
      performance: { e: { exerciseKey: 'Bench Press', sets: [{ setId: 's', actualWeight: weight, actualReps: 5, completed: true }] } },
    },
    ...extra,
  }, { 'Idempotency-Key': key }));

async function everything() {
  const [user] = await db.select().from(users).where(eq(users.id, USER));
  const [stats] = await db.select().from(userStats).where(eq(userStats.userId, USER));
  const [month] = await db.select().from(monthlyStats).where(eq(monthlyStats.userId, USER));
  const [tpl] = await db.select().from(workoutTemplates).where(eq(workoutTemplates.userId, USER));
  const sessions = await db.select().from(workoutSessions).where(eq(workoutSessions.userId, USER));
  const sets = await db.select().from(setEntries).where(eq(setEntries.userId, USER));
  return {
    body: [user.weight, user.weightGoal, user.startingWeight, user.height],
    records: stats.personalRecords,
    totals: [stats.totalVolume, month.volume],
    template: [tpl.totalVolume, tpl.workoutData, tpl.updatedAt],
    sessions: sessions.map(s => [s.totalVolume, s.performanceData]),
    sets: sets.map(s => [s.weight, s.volume, s.reps]),
  };
}

describe.skipIf(!RUN)('switching units (integration)', () => {
  const reset = async () => {
    await db.delete(workoutSessions).where(eq(workoutSessions.userId, USER));
    await db.delete(users).where(eq(users.id, USER));
  };
  beforeEach(async () => {
    signedIn = null;
    await reset();
    await db.insert(users).values({
      id: USER, email: `${USER}@example.com`, useMetric: false, weight: 180, weightGoal: 170, startingWeight: 190, height: 70,
      image: 'https://id.example.com/me.png',
    });
    await db.insert(workoutTemplates).values({ id: `${USER}-t`, userId: USER, name: 'Push', workoutData: template as never, totalVolume: 675 });
    expect((await finish('k1', '2026-12-01T10:00:00.000Z', 135)).status).toBe(200);
  });
  afterAll(async () => {
    await reset();
  });

  test('converts it all, and back again exactly', async () => {
    const before = await everything();
    expect((await profile.PATCH(req({ useMetric: true }))).status).toBe(200);
    const kg = await everything();
    expect(kg.body[0]).toBeCloseTo(81.65, 2);
    expect(kg.body[3]).toBeCloseTo(177.8, 5);
    expect(kg.totals[0]).toBeCloseTo(306.17, 2);
    expect(kg.sets[0][0]).toBeCloseTo(61.235, 3);
    expect(kg.records!['Bench Press'].maxWeight!.value).toBeCloseTo(61.235, 3);
    expect((await profile.PATCH(req({ useMetric: false }))).status).toBe(200);
    expect(await everything()).toEqual(before);
  });

  test('asking for the current unit, or only the label, changes no numbers', async () => {
    const before = await everything();
    await profile.PATCH(req({ useMetric: false }));
    await profile.PATCH(req({ useMetric: true, convert: false }));
    expect(await everything()).toEqual(before);
  });

  test('the profile form converts history but keeps the body figures it sent', async () => {
    const res = await profile.PUT(req({ name: 'A', height: 178, weight: 81.6, weightGoal: 77, useMetric: true }));
    expect(res.status).toBe(200);
    const kg = await everything();
    expect(kg.body[0]).toBe(81.6);
    expect(kg.body[3]).toBe(178);
    expect(kg.sets[0][0]).toBeCloseTo(61.235, 3);
  });

  test('waits for the workout in progress', async () => {
    await db.insert(activeWorkouts).values({ userId: USER, templateId: 'adhoc', data: {} as never, startedAt: new Date() });
    const before = await everything();
    expect((await profile.PATCH(req({ useMetric: true }))).status).toBe(409);
    expect(await everything()).toEqual(before);
  });

  test('a workout finished offline in the old unit is converted when it arrives', async () => {
    await profile.PATCH(req({ useMetric: true }));
    expect((await finish('k2', '2026-12-02T10:00:00.000Z', 225, { useMetric: false })).status).toBe(200);
    const kg = await everything();
    expect(kg.records!['Bench Press'].maxWeight!.value).toBeCloseTo(102.06, 2);
  });

  test('loading the profile from the app leaves the web picture alone', async () => {
    const image = async () => (await db.select({ image: users.image }).from(users).where(eq(users.id, USER)))[0].image;
    await profile.GET();
    expect(await image()).toBe('https://id.example.com/me.png');
    signedIn = { user: { id: USER, image: 'https://id.example.com/new.png' } };
    await profile.GET();
    expect(await image()).toBe('https://id.example.com/new.png');
  });
});
