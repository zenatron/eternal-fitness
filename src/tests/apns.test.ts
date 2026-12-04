import { describe, expect, it } from 'bun:test';
import { generateKeyPairSync, verify } from 'node:crypto';

// A throwaway P-256 key standing in for an Apple .p8, set before the module reads it.
const { privateKey, publicKey } = generateKeyPairSync('ec', { namedCurve: 'P-256' });
process.env.APNS_KEY = privateKey.export({ type: 'pkcs8', format: 'pem' }).toString().replace(/\n/g, '\\n');
process.env.APNS_KEY_ID = 'ABC123DEFG';
process.env.APNS_TEAM_ID = 'TEAM123456';

const { apnsBody, isApnsConfigured, providerToken } = await import('@/lib/apns');

describe('APNs', () => {
  it('reads a key written with escaped newlines', () => {
    expect(isApnsConfigured()).toBe(true);
  });

  it('signs an ES256 provider token Apple can verify', () => {
    const [header, claims, signature] = providerToken(1_800_000_000_000).split('.');
    expect(JSON.parse(Buffer.from(header, 'base64url').toString())).toEqual({ alg: 'ES256', kid: 'ABC123DEFG' });
    expect(JSON.parse(Buffer.from(claims, 'base64url').toString())).toEqual({ iss: 'TEAM123456', iat: 1_800_000_000 });
    const ok = verify('sha256', Buffer.from(`${header}.${claims}`), { key: publicKey, dsaEncoding: 'ieee-p1363' },
      Buffer.from(signature, 'base64url'));
    expect(ok).toBe(true);
  });

  it('reuses the token for 40 minutes, then makes a new one', () => {
    const t0 = 1_900_000_000_000;
    const first = providerToken(t0);
    expect(providerToken(t0 + 39 * 60_000)).toBe(first);
    expect(providerToken(t0 + 41 * 60_000)).not.toBe(first);
  });

  it('builds the aps payload', () => {
    const body = JSON.parse(apnsBody({ title: 'Forge', body: 'Cools in 6 h', tag: 'forge', urgent: true, url: '/' }));
    expect(body.aps).toEqual({
      alert: { title: 'Forge', body: 'Cools in 6 h' },
      sound: 'default',
      'thread-id': 'forge',
      'interruption-level': 'time-sensitive',
    });
    expect(body.url).toBe('/');
  });
});
