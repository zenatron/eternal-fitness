/** Custom exercises: create, list, refuse duplicates, delete. Needs TEST_DATABASE_URL. */
import { afterAll, beforeAll, describe, expect, mock, test } from 'bun:test';
import { eq } from 'drizzle-orm';

const USER = 'it-user-exercises';
mock.module('@/lib/auth', () => ({ getUserId: async () => USER, auth: async () => null }));

const { db } = await import('@/lib/db');
const { users } = await import('@/lib/db/schema');
const { GET, POST } = await import('@/app/api/exercises/route');
const { DELETE } = await import('@/app/api/exercises/[exerciseId]/route');

const RUN = !!process.env.TEST_DATABASE_URL;
const post = (body: unknown) =>
  POST(new Request('http://x/api/exercises', { method: 'POST', body: JSON.stringify(body) }) as never);

describe.skipIf(!RUN)('custom exercises (integration)', () => {
  beforeAll(async () => {
    await db.delete(users).where(eq(users.id, USER));
    await db.insert(users).values({ id: USER, email: `${USER}@example.com` });
  });
  afterAll(async () => {
    await db.delete(users).where(eq(users.id, USER));
  });

  test('added, listed with the library, and removed', async () => {
    const res = await post({ name: 'Zercher Carry', muscles: ['Core'], equipment: ['Barbell'] });
    expect(res.status).toBe(201);
    const { exercise } = (await res.json()).data;
    expect(exercise.slug).toBe('zercher-carry');

    const list = (await (await GET()).json()).data.exercises as { name: string; customId?: string }[];
    expect(list.find(e => e.name === 'Zercher Carry')?.customId).toBe(exercise.customId);
    expect(list.length).toBeGreaterThan(100);

    expect((await post({ name: 'zercher  carry' })).status).toBe(409);

    const del = await DELETE(new Request('http://x'), { params: Promise.resolve({ exerciseId: exercise.customId }) });
    expect(del.status).toBe(200);
  });

  test('a lift already in the library is refused and named', async () => {
    const res = await post({ name: 'bench press' });
    expect(res.status).toBe(409);
    expect((await res.json()).error.details.name).toBe('Bench Press');
  });
});
