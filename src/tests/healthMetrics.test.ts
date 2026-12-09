import { describe, expect, test } from 'bun:test';
import { cleanHealthMetrics, healthMetricsSchema } from '@/lib/workout/healthMetrics';

describe('cleanHealthMetrics', () => {
  test('drops empty fields', () => {
    expect(cleanHealthMetrics({ activity: 'indoorCycle', distance: 12000, avgPower: null, hasRoute: false }))
      .toEqual({ activity: 'indoorCycle', distance: 12000 });
  });

  test('nothing measured is null', () => {
    expect(cleanHealthMetrics({ activity: 'hiit' })).toBeNull();
    expect(cleanHealthMetrics(null)).toBeNull();
    expect(cleanHealthMetrics(undefined)).toBeNull();
  });

  test('rejects impossible values', () => {
    expect(healthMetricsSchema.safeParse({ avgCadence: 900 }).success).toBe(false);
    expect(healthMetricsSchema.safeParse({ distance: -1 }).success).toBe(false);
  });
});
