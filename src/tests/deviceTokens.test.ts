import { describe, expect, it } from 'bun:test';
import { bearerFrom, cleanDeviceName, hashToken, looksLikeDeviceToken } from '@/lib/deviceTokens';

const token = 'eft_' + 'a'.repeat(43);

describe('device tokens', () => {
  it('reads a bearer header, and nothing else', () => {
    expect(bearerFrom(`Bearer ${token}`)).toBe(token);
    expect(bearerFrom(`bearer ${token}`)).toBe(token);
    expect(bearerFrom(token)).toBeNull();
    expect(bearerFrom('Bearer eyJhbGciOi.jwt.value')).toBeNull();
    expect(bearerFrom(null)).toBeNull();
  });

  it('only accepts the exact shape it issues', () => {
    expect(looksLikeDeviceToken(token)).toBe(true);
    expect(looksLikeDeviceToken(token + 'a')).toBe(false);
    expect(looksLikeDeviceToken('eft_' + '!'.repeat(43))).toBe(false);
  });

  it('stores a hash, never the token', () => {
    expect(hashToken(token)).toMatch(/^[0-9a-f]{64}$/);
    expect(hashToken(token)).not.toContain(token);
  });

  it('cleans what a device calls itself', () => {
    expect(cleanDeviceName("Phil's iPhone\n")).toBe("Phil's iPhone");
    expect(cleanDeviceName('   ')).toBe('iPhone');
    expect(cleanDeviceName('x'.repeat(200))).toHaveLength(80);
  });
});

import { exerciseSlug } from '@/lib/exerciseLookup';

describe('exercise slugs', () => {
  it('are lowercase words joined by hyphens', () => {
    expect(exerciseSlug('Dumbbell Bench Press')).toBe('dumbbell-bench-press');
    expect(exerciseSlug('  Push-Up (Weighted) ')).toBe('push-up-weighted');
    expect(exerciseSlug('Café Curl')).toBe('cafe-curl');
    expect(exerciseSlug('!!!')).toBe('');
  });
});
