import { describe, expect, it } from 'bun:test';
import { computeStreakFromDates, forgeHeatAt, FORGE } from '@/lib/workout/completion';

/**
 * The forge: each workout stokes it, the heat halves every FORGE.halfLifeHours,
 * and the streak is how many days in a row it stayed lit. Shared by every
 * completion route and the dashboard.
 *
 * Every date is an explicit UTC instant read back in a named zone, so these
 * pass or fail the same way in a UTC container and on a laptop in New York.
 */

const NY = 'America/New_York';
const TOKYO = 'Asia/Tokyo';

/**
 * `n` days before 2026-08-15 in New York, at the given local hour.
 * August is EDT, UTC-4, so local hour + 4 is the UTC hour.
 */
const daysAgo = (n: number, localHour = 12) => new Date(Date.UTC(2026, 7, 15 - n, localHour + 4, 0, 0));

/** 8pm on 2026-08-15 in New York — which is already the 16th in UTC. */
const NOW = new Date(Date.UTC(2026, 7, 16, 0, 0, 0));

/** Every `gap` days, `count` times, ending `endAgo` days ago. */
const every = (gap: number, count: number, endAgo = 0) =>
  Array.from({ length: count }, (_, i) => daysAgo(endAgo + i * gap));

describe('the forge', () => {
  it('one workout lights it, and it stays lit for about three and a half days', () => {
    const one = [daysAgo(0, 10)];
    expect(forgeHeatAt(one, daysAgo(0, 11))).toBeCloseTo(FORGE.stoke, 1);
    expect(forgeHeatAt(one, daysAgo(-3, 10))).toBeGreaterThanOrEqual(FORGE.lit);
    expect(forgeHeatAt(one, daysAgo(-4, 10))).toBeLessThan(FORGE.lit);
  });

  it('never runs hotter than full', () => {
    const daily = every(1, 20);
    expect(forgeHeatAt(daily, NOW)).toBeLessThanOrEqual(1);
  });

  it('rest days inside a lit run count toward the streak', () => {
    // Monday, Wednesday, Friday for two weeks, the last one today: 12 days lit.
    const result = computeStreakFromDates(every(2, 6), NY, 0, NOW);
    expect(result.currentStreak).toBe(11);
  });

  it('twice a week keeps it lit indefinitely', () => {
    const result = computeStreakFromDates(every(3.5, 26), NY, 0, NOW); // three months
    expect(result.currentStreak).toBeGreaterThanOrEqual(88);
  });

  it('a week off puts it out', () => {
    const result = computeStreakFromDates(every(2, 10, 7), NY, 0, NOW);
    expect(result.currentStreak).toBe(0);
    expect(result.heat).toBeLessThan(FORGE.lit);
    expect(result.coolsAt).toBeNull();
  });

  it('still lit after a long weekend', () => {
    const result = computeStreakFromDates(every(1, 5, 3), NY, 0, NOW);
    expect(result.currentStreak).toBeGreaterThanOrEqual(8);
  });

  it('says when it will cool, consistent with the heat', () => {
    const result = computeStreakFromDates([daysAgo(0, 18)], NY, 0, NOW);
    expect(result.coolsAt).not.toBeNull();
    const just = new Date(result.coolsAt!.getTime() - 60_000);
    const after = new Date(result.coolsAt!.getTime() + 60_000);
    expect(forgeHeatAt([daysAgo(0, 18)], just)).toBeGreaterThanOrEqual(FORGE.lit);
    expect(forgeHeatAt([daysAgo(0, 18)], after)).toBeLessThan(FORGE.lit);
  });

  it('bridges a gap filled in afterwards', () => {
    // Out after a nine-day gap; workouts logged into the middle of it keep
    // the run going.
    const withGap = [daysAgo(0), daysAgo(9)];
    expect(computeStreakFromDates(withGap, NY, 0, NOW).currentStreak).toBe(1);
    const bridged = [daysAgo(0), daysAgo(3), daysAgo(6), daysAgo(9)];
    expect(computeStreakFromDates(bridged, NY, 0, NOW).currentStreak).toBe(10);
  });

  it('does not require the input to be sorted', () => {
    const sorted = computeStreakFromDates([daysAgo(4), daysAgo(2), daysAgo(0)], NY, 0, NOW);
    const shuffled = computeStreakFromDates([daysAgo(2), daysAgo(0), daysAgo(4)], NY, 0, NOW);
    expect(shuffled).toEqual(sorted);
  });

  it('ignores workouts stamped in the future', () => {
    const result = computeStreakFromDates([daysAgo(-2)], NY, 0, NOW);
    expect(result.currentStreak).toBe(0);
    expect(result.lastWorkoutAt).toBeNull();
  });

  it('reports the longest run anywhere in the history', () => {
    // A long run two months ago, a short one now.
    const dates = [...every(2, 15, 60), daysAgo(0)];
    const result = computeStreakFromDates(dates, NY, 0, NOW);
    expect(result.currentStreak).toBe(1);
    expect(result.longestStreak).toBeGreaterThan(28);
  });

  it('never lowers a longest streak already recorded', () => {
    expect(computeStreakFromDates([daysAgo(0)], NY, 120, NOW).longestStreak).toBe(120);
  });

  it('reports the most recent completion as lastWorkoutAt', () => {
    const recent = daysAgo(0, 9);
    const result = computeStreakFromDates([daysAgo(3), recent, daysAgo(1)], NY, 0, NOW);
    expect(result.lastWorkoutAt?.getTime()).toBe(recent.getTime());
  });

  it('handles a user with no completed sessions', () => {
    const result = computeStreakFromDates([], NY, 5, NOW);
    expect(result).toEqual({ currentStreak: 0, longestStreak: 5, lastWorkoutAt: null, heat: 0, coolsAt: null });
  });
});

describe('the forge across time zones', () => {
  it('counts days in the user’s calendar', () => {
    // 9pm New York on the 15th is 01:00 UTC on the 16th. In New York that is
    // today, one day lit; read in UTC it is "today" too — but UTC's today
    // started three hours ago, so its count must not include an extra day.
    const evening = new Date(Date.UTC(2026, 7, 16, 1, 0, 0));
    expect(computeStreakFromDates([evening], NY, 0, new Date(Date.UTC(2026, 7, 16, 2))).currentStreak).toBe(1);
  });

  it('works east of Greenwich too', () => {
    // 8am Tokyo on the 14th, 15th and 16th — the 16th is Tokyo's "today" at NOW.
    const morning = (day: number) => new Date(Date.UTC(2026, 7, day, 23, 0, 0));
    expect(computeStreakFromDates([morning(13), morning(14), morning(15)], TOKYO, 0, NOW).currentStreak).toBe(3);
  });

  it('falls back to UTC rather than throwing on an unknown zone', () => {
    expect(() => computeStreakFromDates([daysAgo(0), daysAgo(1)], 'Not/AZone', 0, NOW)).not.toThrow();
  });
});
