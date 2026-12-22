/** Cheers, crew pictures, gym sync, custom exercises in stats. Needs TEST_DATABASE_URL. */
import { afterAll, beforeAll, describe, expect, mock, test } from 'bun:test';
import { eq, inArray } from 'drizzle-orm';

let me = 'it-crew-a';
mock.module('@/lib/auth', () => ({ getUserId: async () => me, auth: async () => null }));
const pushed: { userId: string; title: string }[] = [];
mock.module('@/lib/push', () => ({
  isPushConfigured: () => true,
  sendPushToUser: async (userId: string, p: { title: string }) => {
    pushed.push({ userId, title: p.title });
    return { sent: 1, failed: 0, pruned: 0 };
  },
}));

const { db } = await import('@/lib/db');
const { idempotencyKeys, userExercises, users, userStats, workoutReactions, workoutSessions } = await import('@/lib/db/schema');
const { syncSetEntries } = await import('@/lib/workout/setEntries');
const { claimIdempotencyKey } = await import('@/lib/idempotency');
const reaction = await import('@/app/api/session/[sessionId]/reaction/route');
const leaderboard = await import('@/app/api/leaderboard/route');
const avatar = await import('@/app/api/crew/[userId]/avatar/route');
const setup = await import('@/app/api/training-setup/route');
const recovery = await import('@/app/api/recovery/route');
const stats = await import('@/app/api/user/stats/route');
const exported = await import('@/app/api/user/export/route');

const RUN = !!process.env.TEST_DATABASE_URL;
const A = 'it-crew-a';
const B = 'it-crew-b';
const json = (method: string, body: unknown) =>
  new Request('http://test/', { method, body: JSON.stringify(body), headers: { 'content-type': 'application/json' } });
const at = (sessionId: string) => ({ params: Promise.resolve({ sessionId }) });
const data = async (r: Response) => (await r.json()).data;

describe.skipIf(!RUN)('crew, setup and custom exercises (integration)', () => {
  let recent = '';
  let old = '';

  beforeAll(async () => {
    await db.delete(userStats).where(inArray(userStats.userId, [A, B]));
    await db.delete(users).where(inArray(users.id, [A, B]));
    await db.insert(users).values([
      { id: A, email: `${A}@example.com`, name: 'Ana', points: 9_000_001 },
      { id: B, email: `${B}@example.com`, name: 'Ben', points: 9_000_000,
        avatarData: `data:image/webp;base64,${Buffer.from('face').toString('base64')}`, avatarUpdatedAt: new Date() },
    ]);
    await db.insert(userStats).values([{ userId: A, totalWorkouts: 1 }, { userId: B, totalWorkouts: 2 }]);
    await db.insert(userExercises).values({ userId: B, name: 'Zercher Hold', slug: 'zercher-hold', muscles: ['Quadriceps'], equipment: ['Barbell'] });
    const performance = {
      x: { exerciseKey: 'Zercher Hold', totalVolume: 1000, sets: [{ setId: 's', actualReps: 10, actualWeight: 100, completed: true }] },
    };
    const day = 86_400_000;
    const rows = await db.insert(workoutSessions).values([
      { userId: B, completedAt: new Date(Date.now() - day), totalVolume: 1000, performanceData: { performance } as never },
      { userId: B, completedAt: new Date(Date.now() - 20 * day), totalVolume: 1000, performanceData: { performance } as never },
    ]).returning();
    [recent, old] = rows.map((r) => r.id);
    for (const r of rows) await syncSetEntries(db, r.id);
  });
  afterAll(async () => {
    await db.delete(userStats).where(inArray(userStats.userId, [A, B]));
    await db.delete(users).where(inArray(users.id, [A, B]));
  });

  test('a cheer shows in Crew, changes in place, and notifies once', async () => {
    me = A;
    expect((await reaction.PUT(json('PUT', { kind: 'fire' }), at(recent))).status).toBe(200);
    expect((await reaction.PUT(json('PUT', { kind: 'clap' }), at(recent))).status).toBe(200);
    expect(pushed).toEqual([{ userId: B, title: 'Ana cheered your workout 🔥' }]);

    const board = await data(await leaderboard.GET());
    const ben = board.leaderboard.find((e: { userId: string }) => e.userId === B);
    expect(ben.latest).toMatchObject({ sessionId: recent, reactions: [{ userId: A, name: 'Ana', kind: 'clap' }] });
    expect(ben.avatarUrl).toMatch(/^\/api\/crew\/it-crew-b\/avatar\?v=\d+$/);

    await reaction.DELETE(new Request('http://test/'), at(recent));
    expect(await db.select().from(workoutReactions).where(eq(workoutReactions.sessionId, recent))).toHaveLength(0);
  });

  test('your own, old, unknown and malformed workouts can’t be cheered', async () => {
    me = B;
    expect((await reaction.PUT(json('PUT', { kind: 'fire' }), at(recent))).status).toBe(400);
    me = A;
    expect((await reaction.PUT(json('PUT', { kind: 'fire' }), at(old))).status).toBe(404);
    expect((await reaction.PUT(json('PUT', { kind: 'fire' }), at('nope'))).status).toBe(404);
    expect((await reaction.PUT(json('PUT', { kind: 'boo' }), at(recent))).status).toBe(400);
  });

  test('crew pictures are for signed-in people', async () => {
    const of = (userId: string) => ({ params: Promise.resolve({ userId }) });
    me = A;
    const r = await avatar.GET(new Request('http://test/'), of(B));
    expect(await r.text()).toBe('face');
    expect((await avatar.GET(new Request('http://test/'), of(A))).status).toBe(404);
    me = '';
    expect((await avatar.GET(new Request('http://test/'), of(B))).status).toBe(401);
  });

  test('gyms are kept without their location', async () => {
    me = A;
    expect((await data(await setup.GET())).setup).toBeNull();
    const gym = { id: crypto.randomUUID(), name: 'Home', equipment: ['dumbbells'] };
    const sent = { gyms: [{ ...gym, latitude: 40.7, longitude: -74 }], favoriteExercises: ['Bench Press'] };
    expect((await setup.PUT(json('PUT', sent))).status).toBe(200);
    expect((await data(await setup.GET())).setup).toEqual({ gyms: [gym], favoriteExercises: ['Bench Press'] });
    expect((await setup.PUT(json('PUT', { gyms: 'x' }))).status).toBe(400);
  });

  test('a custom exercise counts in recovery, stats and the export', async () => {
    me = B;
    const { NextRequest } = await import('next/server');
    const { events } = await data(await recovery.GET(new NextRequest('http://test/api/recovery')));
    expect(events).toHaveLength(1);
    expect(Object.values(events[0].load as Record<string, number>).some((v) => v > 0)).toBe(true);

    const s = await data(await stats.GET());
    expect(s.topExercises).toEqual([
      { exerciseKey: 'Zercher Hold', name: 'Zercher Hold', totalVolume: 2000, sessionCount: 2, maxWeight: 100 },
    ]);

    const e = await (await exported.GET()).json();
    expect(e.customExercises.map((x: { name: string }) => x.name)).toEqual(['Zercher Hold']);
  });

  test('one key on two endpoints is two writes', async () => {
    const claims = await db.transaction(async (tx) => [
      await claimIdempotencyKey(tx, A, 'k', 'one'),
      await claimIdempotencyKey(tx, A, 'k', 'two'),
      await claimIdempotencyKey(tx, A, 'k', 'two'),
    ]);
    expect(claims.map((c) => c.status)).toEqual(['claimed', 'claimed', 'in-flight']);
    await db.delete(idempotencyKeys).where(eq(idempotencyKeys.userId, A));
  });
});
