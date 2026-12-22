/**
 * /api/session/active for a workout started on a phone with no signal and
 * handed over later. Needs TEST_DATABASE_URL; skips without it.
 */
import { afterAll, beforeEach, describe, expect, mock, test } from 'bun:test';
import { eq } from 'drizzle-orm';

const USER = 'it-active-workout';
mock.module('@/lib/auth', () => ({ getUserId: async () => USER, auth: async () => null }));

const { db } = await import('@/lib/db');
const { activeWorkouts, users } = await import('@/lib/db/schema');
const { DELETE, GET, PATCH, POST } = await import('@/app/api/session/active/route');

const RUN = !!process.env.TEST_DATABASE_URL;
const URL_ = 'http://x/api/session/active';
const call = (method: string, body?: unknown, query = '') =>
  new Request(URL_ + query, {
    method,
    headers: { 'Content-Type': 'application/json' },
    body: body === undefined ? undefined : JSON.stringify(body),
  }) as never;

const template = { metadata: { name: 'Push' }, exercises: [] };
const start = (startedAt?: string) => POST(call('POST', { templateId: 'adhoc', templateName: 'Push', template, startedAt }));
const current = async () => (await (await GET()).json()).data.activeSession;
const ago = (minutes: number) => new Date(Date.now() - minutes * 60_000).toISOString();

describe.skipIf(!RUN)('the workout in progress (integration)', () => {
  const reset = () => db.delete(users).where(eq(users.id, USER));
  beforeEach(async () => {
    await reset();
    await db.insert(users).values({ id: USER, email: `${USER}@example.com` });
  });
  afterAll(async () => {
    await reset();
  });

  test('keeps the start of a workout that began offline', async () => {
    const at = ago(40);
    expect((await start(at)).status).toBe(200);
    expect((await current()).startedAt).toBe(at);
    const [row] = await db.select().from(activeWorkouts).where(eq(activeWorkouts.userId, USER));
    expect(row.startedAt.toISOString()).toBe(at);
  });

  test('half a body or a missing template is a bad request, not a crash', async () => {
    const cut = (method: string) =>
      new Request(URL_, { method, headers: { 'Content-Type': 'application/json' }, body: '{"version":1,"perf' }) as never;
    expect((await POST(cut('POST'))).status).toBe(400);
    expect((await POST(call('POST', { templateId: 'adhoc', templateName: 'Push' }))).status).toBe(400);
    await start();
    expect((await PATCH(cut('PATCH'))).status).toBe(400);
    expect(await current()).not.toBeNull();
  });

  test('refuses a start in the future or long past', async () => {
    expect((await start(ago(-60))).status).toBe(400);
    expect((await start(ago(60 * 24 * 8))).status).toBe(400);
  });

  test('an old discard leaves a workout started since alone', async () => {
    const at = ago(10);
    await start(at);
    expect((await DELETE(call('DELETE', undefined, `?startedAt=${encodeURIComponent(ago(90))}`))).status).toBe(200);
    expect(await current()).not.toBeNull();
    expect((await DELETE(call('DELETE', undefined, `?startedAt=${encodeURIComponent(at)}`))).status).toBe(200);
    expect(await current()).toBeNull();
  });

  test('sets from one workout cannot be written into another with the same version', async () => {
    const at = ago(10);
    await start(at);
    const wrong = await PATCH(call('PATCH', { startedAt: ago(90), version: 1, sessionNotes: 'other' }));
    expect(wrong.status).toBe(409);
    const right = await PATCH(call('PATCH', { startedAt: at, version: 1, sessionNotes: 'mine' }));
    expect(right.status).toBe(200);
    expect((await current()).sessionNotes).toBe('mine');
    expect((await current()).startedAt).toBe(at);
  });
});
