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
 * Levelling is a quadratic curve: level N starts at (N-1)^2 * 15 points.
 * These are worth pinning because the curve is displayed on the profile and on
 * every victory screen, and because points only ever accumulate — a bug here
 * cannot self-correct.
 */

describe('getLevel', () => {
  test('starts at level 1, not 0', () => {
    expect(getLevel(0)).toBe(1);
    expect(getLevel(1)).toBe(1);
    expect(getLevel(14)).toBe(1);
  });

  test('crosses at the documented thresholds', () => {
    // (N-1)^2 * 15
    expect(getLevel(15)).toBe(2);
    expect(getLevel(59)).toBe(2);
    expect(getLevel(60)).toBe(3);
    expect(getLevel(135)).toBe(4);
    expect(getLevel(4860)).toBe(19);
    expect(getLevel(147_015)).toBe(100);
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
    // Level 2 starts at 15, so at 0 points you need 15 more.
    expect(getXPForNextLevel(0)).toBe(15);
    expect(getXPForNextLevel(14)).toBe(1);
    // At exactly 15 you are level 2, and level 3 starts at 60.
    expect(getXPForNextLevel(15)).toBe(45);
  });

  test('is always positive', () => {
    for (let points = 0; points <= 50_000; points += 313) {
      expect(getXPForNextLevel(points)).toBeGreaterThan(0);
    }
  });
});

describe('getLevelProgress', () => {
  test('sits at 0% on a level boundary', () => {
    const p = getLevelProgress(15);
    expect(p.currentLevel).toBe(2);
    expect(p.currentLevelXP).toBe(15);
    expect(p.nextLevelXP).toBe(60);
    expect(p.progressInLevel).toBe(0);
    expect(p.percent).toBe(0);
  });

  test('reports partial progress within a level', () => {
    // Level 2 spans 15..60, so 37 is 22/45 through it.
    const p = getLevelProgress(37);
    expect(p.currentLevel).toBe(2);
    expect(p.progressInLevel).toBe(22);
    expect(p.percent).toBe(Math.round((22 / 45) * 100));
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
    expect(getLevelTitle(15)).toBe('Aluminium');
    expect(getLevelTitle(29)).toBe('Gold');
    expect(getLevelTitle(30)).toBe('Inconel');
    expect(getLevelTitle(99)).toBe('Carbide');
    expect(getLevelTitle(100)).toBe('Neutronium');
    expect(getLevelTitle(999)).toBe('Neutronium');
  });

  test('never falls below the first rank', () => {
    expect(getLevelTitle(0)).toBe('Gallium');
    expect(getLevelTitle(-5)).toBe('Gallium');
  });

  test('fifteen ranks on round levels, each melting hotter and spanning at least as many levels', () => {
    expect(METAL_TIERS.map((t) => t.minLevel)).toEqual([1, 3, 5, 10, 15, 20, 25, 30, 40, 50, 60, 70, 80, 90, 100]);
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

  test('the first workout reaches lead, the third rank', () => {
    expect(getLevel(250)).toBe(5);
    expect(getLevelTitle(getLevel(250))).toBe('Lead');
  });

  test('levels come often; the top ranks take years', () => {
    expect(weeksTo(10)).toBeLessThan(2);
    expect(weeksTo(20)).toBeLessThan(8);
    expect(weeksTo(50)).toBeGreaterThan(36);
    expect(weeksTo(100)).toBeGreaterThan(156);
  });

  test('each rank takes more XP to cross than the one before', () => {
    let previous = 0;
    for (let i = 1; i < METAL_TIERS.length; i++) {
      const span = getXPForLevel(METAL_TIERS[i].minLevel) - getXPForLevel(METAL_TIERS[i - 1].minLevel);
      expect(span).toBeGreaterThan(previous);
      previous = span;
    }
  });
});
