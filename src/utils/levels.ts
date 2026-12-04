/*
 * Level N starts at 50·(N−1)² XP, so level N to N+1 costs 100·N − 50.
 *
 * Against a typical session (100 XP + 10 a set, so ~250) at 3–4 a week:
 * level 5 in the first week or two, 10 in about a month, 20 by month five,
 * 30 in about a year, 50 after two to three years. Early levels come every
 * couple of sessions; by level 30 each one is about three weeks of training.
 */
const XP_PER_LEVEL_BASE = 50;

export function getLevel(points: number): number {
  if (points < 0) return 1;
  return Math.floor(Math.sqrt(points / XP_PER_LEVEL_BASE)) + 1;
}

export function getXPForLevel(level: number): number {
  if (level <= 1) return 0;
  return (level - 1) * (level - 1) * XP_PER_LEVEL_BASE;
}

export function getXPForNextLevel(points: number): number {
  const currentLevel = getLevel(points);
  const nextLevelXP = getXPForLevel(currentLevel + 1);
  return nextLevelXP - points;
}

export function getLevelProgress(points: number): {
  currentLevel: number;
  currentLevelXP: number;
  nextLevelXP: number;
  progressInLevel: number;
  percent: number;
} {
  const currentLevel = getLevel(points);
  const currentLevelXP = getXPForLevel(currentLevel);
  const nextLevelXP = getXPForLevel(currentLevel + 1);
  /*
   * Clamped at zero. getLevel() floors a negative balance at level 1, but this
   * function did not floor the points, so -50 points produced progressInLevel
   * of -50 and a percent of -200 — rendering an inverted progress bar. Points
   * should never go negative, but this is what draws the bar and it should not
   * be the thing that turns a data problem into a visual one.
   */
  const progressInLevel = Math.max(0, points - currentLevelXP);
  const range = nextLevelXP - currentLevelXP;
  const percent =
    range > 0 ? Math.max(0, Math.min(100, Math.round((progressInLevel / range) * 100))) : 100;
  return { currentLevel, currentLevelXP, nextLevelXP, progressInLevel, percent };
}

/**
 * Ranks are the colours a smith reads heat by. Before pyrometers, a smith
 * judged temperature by the steel's glow: dull red, cherry, orange, yellow,
 * white, and at welding heat the surface throws sparks. A rank is how hot
 * you have made yourself; each band is longer than the last.
 */
export interface HeatTier {
  key: 'black' | 'dull-red' | 'cherry' | 'orange' | 'yellow' | 'white' | 'welding';
  name: string;
  minLevel: number;
  /** The approximate temperature that colour means, in °C. */
  celsius: number;
  /** The colour of steel at that heat. */
  color: string;
}

export const HEAT_TIERS: readonly HeatTier[] = [
  { key: 'black', name: 'Black Heat', minLevel: 1, celsius: 450, color: '#5A524D' },
  { key: 'dull-red', name: 'Dull Red', minLevel: 5, celsius: 650, color: '#8E2A1B' },
  { key: 'cherry', name: 'Cherry', minLevel: 10, celsius: 800, color: '#C8321F' },
  { key: 'orange', name: 'Orange', minLevel: 20, celsius: 950, color: '#EC6A1C' },
  { key: 'yellow', name: 'Yellow', minLevel: 30, celsius: 1100, color: '#F7B32B' },
  { key: 'white', name: 'White', minLevel: 40, celsius: 1250, color: '#FFF0C4' },
  { key: 'welding', name: 'Welding Heat', minLevel: 50, celsius: 1350, color: '#FFFFFF' },
];

export function getHeatTier(level: number): HeatTier {
  let tier = HEAT_TIERS[0];
  for (const t of HEAT_TIERS) if (level >= t.minLevel) tier = t;
  return tier;
}

/** The rank's name: the heat this level has reached. */
export function getLevelTitle(level: number): string {
  return getHeatTier(level).name;
}
