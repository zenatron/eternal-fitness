import { describe, test, expect } from 'bun:test';
import {
  getLevel,
  getXPForLevel,
  getXPForNextLevel,
  getLevelProgress,
  getLevelTitle,
  METAL_TIERS,
} from '@/utils/levels';

/**
 * Levelling is a quadratic curve: level N starts at (N-1)^2 * 50 points.
 * These are worth pinning because the curve is displayed on the profile and on
 * every victory screen, and because points only ever accumulate — a bug here
 * cannot self-correct.
 */

describe('getLevel', () => {
  test('starts at level 1, not 0', () => {
    expect(getLevel(0)).toBe(1);
    expect(getLevel(1)).toBe(1);
    expect(getLevel(24)).toBe(1);
  });

  test('crosses at the documented thresholds', () => {
    // (N-1)^2 * 50
    expect(getLevel(50)).toBe(2);
    expect(getLevel(199)).toBe(2);
    expect(getLevel(200)).toBe(3);
    expect(getLevel(450)).toBe(4);
    expect(getLevel(5000)).toBe(11);
  });

  test('never returns below 1, even for negative points', () => {
    expect(getLevel(-1)).toBe(1);
    expect(getLevel(-100000)).toBe(1);
  });

  test('is monotonic across the realistic range', () => {
    let previous = getLevel(0);
    for (let points = 0; points <= 300_000; points += 137) {
      const level = getLevel(points);
      expect(level).toBeGreaterThanOrEqual(previous);
      previous = level;
    }
  });
});

describe('getXFForLevel / getLevel round trip', () => {
  test('the XP for a level is exactly enough to be that level', () => {
    for (let level = 1; level <= 120; level++) {
      const threshold = getXPForLevel(level);
      expect(getLevel(threshold)).toBe(level);
      // And one point short is the level below (except at level 1, the floor).
      if (level > 1) expect(getLevel(threshold - 1)).toBe(level - 1);
    }
  });

  test('levels 0 and 1 both cost nothing', () => {
    expect(getXPForLevel(0)).toBe(0);
    expect(getXPForLevel(1)).toBe(0);
  });
});

describe('getXPForNextLevel', () => {
  test('reports the points still needed, not the next threshold', () => {
    // Level 2 starts at 50, so at 0 points you need 50 more.
    expect(getXPForNextLevel(0)).toBe(50);
    expect(getXPForNextLevel(49)).toBe(1);
    // At exactly 50 you are level 2, and level 3 starts at 200.
    expect(getXPForNextLevel(50)).toBe(150);
  });

  test('is always positive', () => {
    for (let points = 0; points <= 50_000; points += 313) {
      expect(getXPForNextLevel(points)).toBeGreaterThan(0);
    }
  });
});

describe('getLevelProgress', () => {
  test('sits at 0% on a level boundary', () => {
    const p = getLevelProgress(50);
    expect(p.currentLevel).toBe(2);
    expect(p.currentLevelXP).toBe(50);
    expect(p.nextLevelXP).toBe(200);
    expect(p.progressInLevel).toBe(0);
    expect(p.percent).toBe(0);
  });

  test('reports partial progress within a level', () => {
    // Level 2 spans 50..200, so 124 is 74/150 through it.
    const p = getLevelProgress(124);
    expect(p.currentLevel).toBe(2);
    expect(p.progressInLevel).toBe(74);
    expect(p.percent).toBe(Math.round((74 / 150) * 100));
  });

  test('percent stays within 0-100 across the range', () => {
    for (let points = 0; points <= 100_000; points += 97) {
      const p = getLevelProgress(points);
      expect(p.percent).toBeGreaterThanOrEqual(0);
      expect(p.percent).toBeLessThanOrEqual(100);
      expect(p.progressInLevel).toBeGreaterThanOrEqual(0);
    }
  });

  test('handles zero and negative points without going backwards', () => {
    expect(getLevelProgress(0).currentLevel).toBe(1);
    expect(getLevelProgress(0).percent).toBe(0);
    const negative = getLevelProgress(-50);
    expect(negative.currentLevel).toBe(1);
    expect(negative.percent).toBeGreaterThanOrEqual(0);
  });
});

describe('getLevelTitle', () => {
  test('names the metal each level has reached', () => {
    expect(getLevelTitle(1)).toBe('Gallium');
    expect(getLevelTitle(2)).toBe('Gallium');
    expect(getLevelTitle(3)).toBe('Bismuth');
    expect(getLevelTitle(10)).toBe('Aluminium');
    expect(getLevelTitle(19)).toBe('Gold');
    expect(getLevelTitle(20)).toBe('Inconel');
    expect(getLevelTitle(54)).toBe('Carbide');
    expect(getLevelTitle(55)).toBe('Neutronium');
    expect(getLevelTitle(999)).toBe('Neutronium');
  });

  test('never falls below the first rank', () => {
    expect(getLevelTitle(0)).toBe('Gallium');
    expect(getLevelTitle(-5)).toBe('Gallium');
  });

  test('fifteen ranks, each melting hotter and lasting at least as long', () => {
    expect(METAL_TIERS.length).toBe(15);
    for (let i = 1; i < METAL_TIERS.length; i++) {
      const prev = METAL_TIERS[i - 1].celsius!, cur = METAL_TIERS[i].celsius;
      if (cur !== null) expect(cur).toBeGreaterThan(prev);
      if (i > 1) {
        const before = METAL_TIERS[i - 1].minLevel - METAL_TIERS[i - 2].minLevel;
        const now = METAL_TIERS[i].minLevel - METAL_TIERS[i - 1].minLevel;
        expect(now).toBeGreaterThanOrEqual(before);
      }
    }
    expect(METAL_TIERS.at(-1)!.celsius).toBeNull();
  });
});

describe('pacing', () => {
  // A steady lifter: 3.5 sessions a week of ~15 completed sets (250 XP each).
  const perWeek = 3.5 * 250;
  const weeksTo = (level: number) => getXPForLevel(level) / perWeek;

  test('the first workout is a level, but not three', () => {
    expect(getLevel(250)).toBe(3);
    expect(getLevel(100)).toBe(2);
  });

  test('levels come quickly at first and slow down later', () => {
    expect(weeksTo(10)).toBeLessThan(6);
    expect(weeksTo(20)).toBeGreaterThan(16);
    expect(weeksTo(30)).toBeGreaterThan(40);
    expect(weeksTo(50)).toBeGreaterThan(104);
  });
});
