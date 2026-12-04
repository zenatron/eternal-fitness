/*
 * Level 2 comes at 250 XP, so every first workout levels up once, and level 3
 * at 875. From there, level N to N+1 costs 400 + 25·N: about one and a half
 * workouts early on, five around level 50, nine near level 100.
 *
 * Against a typical session (~400 XP: 100 for finishing, 10 a set, 25 for
 * each exercise that beats its best) at 3–4 a week: Bismuth in the first
 * week, Bronze in about ten weeks, Titanium in under a year, Neutronium in
 * about three years. One workout never carries you through a whole rank.
 */
const FIRST_LEVEL_XP = 250;
const LEVEL_COST_BASE = 400;
const LEVEL_COST_STEP = 25;

/** XP at which `level` starts. */
export function getXPForLevel(level: number): number {
  if (level <= 1) return 0;
  if (level === 2) return FIRST_LEVEL_XP;
  // Σ over k = 1…level−1 of (400 + 25k): the cost of each step on the way.
  const n = level - 1;
  return LEVEL_COST_BASE * n + (LEVEL_COST_STEP * n * (n + 1)) / 2;
}

export function getLevel(points: number): number {
  if (!(points >= FIRST_LEVEL_XP)) return 1;
  // Invert 12.5·n² + 412.5·n = points for n = level − 1, then settle any
  // floating-point miss against the exact thresholds.
  const a = LEVEL_COST_STEP / 2;
  const b = LEVEL_COST_BASE + LEVEL_COST_STEP / 2;
  let level = Math.floor((-b + Math.sqrt(b * b + 4 * a * points)) / (2 * a)) + 1;
  while (getXPForLevel(level + 1) <= points) level++;
  while (level > 2 && getXPForLevel(level) > points) level--;
  return Math.max(2, level);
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
 * Ranks are metals, in the order of the heat it takes to melt them: a
 * gallium spoon melts in your hand, tungsten holds out past 3,400 °C. A rank
 * is the hardest metal your forge can work so far; each starts on a round
 * level and spans at least as many levels as the last. The last rank is
 * neutron-star matter, which no forge melts at all.
 */
export interface MetalTier {
  key: string;
  name: string;
  minLevel: number;
  /** Melting point in °C (approximate for alloys); null for neutronium. */
  celsius: number | null;
  /** The ingot's colour. */
  color: string;
}

export const METAL_TIERS: readonly MetalTier[] = [
  { key: 'gallium', name: 'Gallium', minLevel: 1, celsius: 30, color: '#C9D1D6' },
  { key: 'bismuth', name: 'Bismuth', minLevel: 3, celsius: 271, color: '#B98FC4' },
  { key: 'lead', name: 'Lead', minLevel: 5, celsius: 327, color: '#6E7378' },
  { key: 'magnesium', name: 'Magnesium', minLevel: 10, celsius: 650, color: '#DADAD3' },
  { key: 'aluminium', name: 'Aluminium', minLevel: 15, celsius: 660, color: '#B4B9BE' },
  { key: 'bronze', name: 'Bronze', minLevel: 20, celsius: 950, color: '#B07A3A' },
  { key: 'gold', name: 'Gold', minLevel: 25, celsius: 1064, color: '#E0B341' },
  { key: 'inconel', name: 'Inconel', minLevel: 30, celsius: 1330, color: '#8C8A80' },
  { key: 'damascus', name: 'Damascus', minLevel: 40, celsius: 1425, color: '#5F6266' },
  { key: 'titanium', name: 'Titanium', minLevel: 50, celsius: 1668, color: '#7D86B0' },
  { key: 'iridium', name: 'Iridium', minLevel: 60, celsius: 2446, color: '#DCD8CB' },
  { key: 'osmium', name: 'Osmium', minLevel: 70, celsius: 3033, color: '#8FA6BF' },
  { key: 'tungsten', name: 'Tungsten', minLevel: 80, celsius: 3422, color: '#55595E' },
  { key: 'carbide', name: 'Carbide', minLevel: 90, celsius: 3990, color: '#34363B' },
  { key: 'neutronium', name: 'Neutronium', minLevel: 100, celsius: null, color: '#E6EEFF' },
];

export function getMetalTier(level: number): MetalTier {
  let tier = METAL_TIERS[0];
  for (const t of METAL_TIERS) if (level >= t.minLevel) tier = t;
  return tier;
}

/** The rank's name: the metal this level has reached. */
export function getLevelTitle(level: number): string {
  return getMetalTier(level).name;
}
