import { createPrivateKey, sign, type KeyObject } from 'node:crypto';
import http2 from 'node:http2';
import { eq, inArray } from 'drizzle-orm';
import { db } from '@/lib/db';
import { apnsRegistrations } from '@/lib/db/schema';
import type { PushPayload, PushResult } from '@/lib/push';

/**
 * Notifications to the iOS app through Apple's push service.
 *
 * Optional, like Web Push: without these four variables it is a no-op.
 *
 *   APNS_KEY      the .p8 key's contents (newlines may be written as \n)
 *   APNS_KEY_ID   the key's 10-character id
 *   APNS_TEAM_ID  the team that signs the app
 *   APNS_TOPIC    the app's bundle id, com.eternalfitness.app unless changed
 *
 * The key must come from the same Apple developer team that builds the app:
 * a self-hosted server can only reach the copy of Eternal its owner signed.
 */
interface ApnsConfig { key: KeyObject; keyId: string; teamId: string; topic: string }

/** Read on first use rather than at import, so the environment is settled. */
let config: ApnsConfig | null | undefined;

function apnsConfig(): ApnsConfig | null {
  if (config !== undefined) return config;
  const keyText = process.env.APNS_KEY?.replace(/\\n/g, '\n');
  const keyId = process.env.APNS_KEY_ID;
  const teamId = process.env.APNS_TEAM_ID;
  config = null;
  if (keyText && keyId && teamId) {
    try {
      config = { key: createPrivateKey(keyText), keyId, teamId, topic: process.env.APNS_TOPIC ?? 'com.eternalfitness.app' };
    } catch (error) {
      console.error('Invalid APNS_KEY; iOS notifications disabled:', error);
    }
  }
  return config;
}

export function isApnsConfigured(): boolean {
  return apnsConfig() !== null;
}

const HOSTS = {
  production: 'https://api.push.apple.com',
  sandbox: 'https://api.sandbox.push.apple.com',
} as const;
export type ApnsEnvironment = keyof typeof HOSTS;

/** Apple accepts a provider token for an hour and rejects one refreshed more than every 20 minutes. */
let cachedJwt: { value: string; issuedAt: number } | null = null;

/** Exported for tests. */
export function providerToken(now = Date.now()): string {
  if (cachedJwt && now - cachedJwt.issuedAt < 40 * 60 * 1000) return cachedJwt.value;
  const encode = (o: object) => Buffer.from(JSON.stringify(o)).toString('base64url');
  const iat = Math.floor(now / 1000);
  const { key, keyId, teamId } = apnsConfig()!;
  const unsigned = `${encode({ alg: 'ES256', kid: keyId })}.${encode({ iss: teamId, iat })}`;
  const signature = sign('sha256', Buffer.from(unsigned), { key, dsaEncoding: 'ieee-p1363' }).toString('base64url');
  cachedJwt = { value: `${unsigned}.${signature}`, issuedAt: now };
  return cachedJwt.value;
}

/** The aps dictionary for a payload. Exported for tests. */
export function apnsBody(payload: PushPayload): string {
  return JSON.stringify({
    aps: {
      alert: { title: payload.title, body: payload.body },
      sound: 'default',
      ...(payload.tag ? { 'thread-id': payload.tag } : {}),
      ...(payload.urgent ? { 'interruption-level': 'time-sensitive' } : {}),
    },
    ...(payload.url ? { url: payload.url } : {}),
  });
}

interface Delivery { status: number; reason?: string }

/** One HTTP/2 session per host, kept open: Apple asks providers to reuse connections. */
const sessions = new Map<ApnsEnvironment, http2.ClientHttp2Session>();

function sessionFor(env: ApnsEnvironment): http2.ClientHttp2Session {
  const existing = sessions.get(env);
  if (existing && !existing.closed && !existing.destroyed) return existing;
  const session = http2.connect(HOSTS[env]);
  session.on('error', () => sessions.delete(env));
  session.on('close', () => sessions.delete(env));
  session.unref();
  sessions.set(env, session);
  return session;
}

function deliver(env: ApnsEnvironment, deviceToken: string, body: string, payload: PushPayload): Promise<Delivery> {
  return new Promise((resolve, reject) => {
    const request = sessionFor(env).request({
      ':method': 'POST',
      ':path': `/3/device/${deviceToken}`,
      authorization: `bearer ${providerToken()}`,
      'apns-topic': apnsConfig()!.topic,
      'apns-push-type': 'alert',
      'apns-priority': payload.urgent ? '10' : '5',
      'apns-expiration': String(Math.floor(Date.now() / 1000) + 24 * 3600),
      ...(payload.tag ? { 'apns-collapse-id': payload.tag.slice(0, 64) } : {}),
    });
    let status = 0;
    let data = '';
    request.setEncoding('utf8');
    request.on('response', (headers) => { status = Number(headers[':status']); });
    request.on('data', (chunk) => { data += chunk; });
    request.on('end', () => {
      let reason: string | undefined;
      try { reason = data ? JSON.parse(data).reason : undefined; } catch { /* empty body on success */ }
      resolve({ status, reason });
    });
    request.on('error', reject);
    request.setTimeout(10_000, () => request.close(http2.constants.NGHTTP2_CANCEL));
    request.end(body);
  });
}

/** Reasons that mean the token will never work again; the row is deleted. */
const DEAD = new Set(['BadDeviceToken', 'Unregistered', 'DeviceTokenNotForTopic', 'ExpiredToken']);

export async function sendApnsToUser(userId: string, payload: PushPayload): Promise<PushResult> {
  if (!isApnsConfigured()) return { sent: 0, failed: 0, pruned: 0 };
  const rows = await db.select().from(apnsRegistrations).where(eq(apnsRegistrations.userId, userId));
  if (rows.length === 0) return { sent: 0, failed: 0, pruned: 0 };

  const body = apnsBody(payload);
  const dead: string[] = [];
  let sent = 0, failed = 0;
  await Promise.all(rows.map(async (row) => {
    try {
      const env: ApnsEnvironment = row.environment === 'sandbox' ? 'sandbox' : 'production';
      const result = await deliver(env, row.token, body, payload);
      if (result.status === 200) sent += 1;
      else if (result.status === 410 || DEAD.has(result.reason ?? '')) dead.push(row.id);
      else {
        console.error('APNs delivery failed:', result.status, result.reason);
        failed += 1;
      }
    } catch (error) {
      console.error('APNs request failed:', error);
      failed += 1;
    }
  }));

  if (dead.length > 0) await db.delete(apnsRegistrations).where(inArray(apnsRegistrations.id, dead));
  return { sent, failed, pruned: dead.length };
}
