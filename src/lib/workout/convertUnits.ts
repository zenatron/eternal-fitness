import { asc, and, eq, gt, sql, type SQL } from 'drizzle-orm';
import type { AnyPgColumn } from 'drizzle-orm/pg-core';
import {
  activeWorkouts,
  monthlyStats,
  setEntries,
  userStats,
  users,
  workoutSessions,
  workoutTemplates,
} from '@/lib/db/schema';
import type { Tx } from '@/lib/workout/completion';
import type { UserPersonalRecords } from '@/types/personalRecords';

/**
 * Weights are stored as the number the person typed, in whichever unit their
 * account uses. Changing the unit therefore has to change every stored
 * weight with it, all at once, or 135 lbs of history becomes 135 kg.
 */
export const LB_PER_KG = 2.20462262;
const CM_PER_INCH = 2.54;

/**
 * Kept at full precision, so switching there and back changes nothing. A
 * result within a millionth of a round hundredth is that hundredth: 135 lbs
 * comes back as 135, not 134.99999999999997.
 */
export function convertMass(value: number, toMetric: boolean): number {
  return snap(toMetric ? value / LB_PER_KG : value * LB_PER_KG);
}

function convertLength(value: number, toMetric: boolean): number {
  return snap(toMetric ? value * CM_PER_INCH : value / CM_PER_INCH);
}

function snap(n: number): number {
  const rounded = Math.round(n * 100) / 100;
  return Math.abs(rounded - n) < 1e-6 ? rounded : n;
}

/** Every key that holds a mass (or mass × reps) in the workout JSON. */
const MASS_KEYS = new Set(['targetWeight', 'actualWeight', 'totalVolume', 'volume']);
/** Legacy records say what they measured in `type`. */
const MASS_RECORD_TYPES = new Set(['weight', 'volume']);
const RECORD_FIELDS = ['value', 'previousBest', 'improvement'];

/** A copy of workout JSON (a template, a performance, a session) with its weights converted. */
export function convertWorkoutJson<T>(json: T, toMetric: boolean): T {
  const walk = (node: unknown): unknown => {
    if (Array.isArray(node)) return node.map(walk);
    if (!node || typeof node !== 'object' || node instanceof Date) return node;
    const source = node as Record<string, unknown>;
    const isMassRecord =
      typeof source.type === 'string' &&
      typeof source.exerciseKey === 'string' &&
      MASS_RECORD_TYPES.has(source.type);
    return Object.fromEntries(
      Object.entries(source).map(([key, value]) => {
        const isMass = MASS_KEYS.has(key) || (isMassRecord && RECORD_FIELDS.includes(key));
        return [key, isMass && typeof value === 'number' ? convertMass(value, toMetric) : walk(value)];
      }),
    );
  };
  return walk(json) as T;
}

export function convertRecords(records: UserPersonalRecords, toMetric: boolean): UserPersonalRecords {
  const mass = (n: number) => convertMass(n, toMetric);
  return Object.fromEntries(
    Object.entries(records).map(([name, r]) => [
      name,
      {
        ...r,
        ...(r.maxOneRepMax && {
          maxOneRepMax: { ...r.maxOneRepMax, value: mass(r.maxOneRepMax.value), weight: mass(r.maxOneRepMax.weight) },
        }),
        ...(r.maxWeight && { maxWeight: { ...r.maxWeight, value: mass(r.maxWeight.value) } }),
        ...(r.maxVolume && {
          maxVolume: { ...r.maxVolume, value: mass(r.maxVolume.value), avgWeight: mass(r.maxVolume.avgWeight) },
        }),
      },
    ]),
  );
}

export class WorkoutInProgressError extends Error {}

const BATCH = 200;

/**
 * Switches the account's unit and converts everything stored in it. Refuses
 * while a workout is in progress: the phone holding it has weights in the old
 * unit and would write them back over the converted ones.
 *
 * `body: false` leaves weight, goal and height to the caller, for a profile
 * form that already sends them in the new unit. Returns false when the
 * account already uses that unit.
 */
export async function convertUserUnits(
  tx: Tx,
  userId: string,
  toMetric: boolean,
  { body = true }: { body?: boolean } = {},
): Promise<boolean> {
  const [user] = await tx
    .select({
      useMetric: users.useMetric,
      weight: users.weight,
      weightGoal: users.weightGoal,
      startingWeight: users.startingWeight,
      height: users.height,
    })
    .from(users)
    .where(eq(users.id, userId))
    // Completions take the same lock, so none lands half in each unit.
    .for('no key update');
  if (!user || user.useMetric === toMetric) return false;

  const [active] = await tx
    .select({ userId: activeWorkouts.userId })
    .from(activeWorkouts)
    .where(eq(activeWorkouts.userId, userId));
  if (active) throw new WorkoutInProgressError('A workout is in progress');

  const mass = (n: number | null) => (n == null ? null : convertMass(n, toMetric));
  await tx
    .update(users)
    .set({
      useMetric: toMetric,
      startingWeight: mass(user.startingWeight),
      ...(body && {
        weight: mass(user.weight),
        weightGoal: mass(user.weightGoal),
        height: user.height == null ? null : convertLength(user.height, toMetric),
      }),
    })
    .where(eq(users.id, userId));

  const massSql = (column: AnyPgColumn): SQL => {
    const raw = toMetric ? sql`(${column} / ${LB_PER_KG}::float8)` : sql`(${column} * ${LB_PER_KG}::float8)`;
    const rounded = sql`round(${raw}::numeric, 2)::float8`;
    return sql`case when abs(${rounded} - ${raw}) < 1e-6 then ${rounded} else ${raw} end`;
  };

  const templates = await tx
    .select({ id: workoutTemplates.id, data: workoutTemplates.workoutData, updatedAt: workoutTemplates.updatedAt })
    .from(workoutTemplates)
    .where(eq(workoutTemplates.userId, userId));
  for (const t of templates) {
    await tx
      .update(workoutTemplates)
      .set({
        workoutData: t.data ? convertWorkoutJson(t.data, toMetric) : t.data,
        totalVolume: massSql(workoutTemplates.totalVolume),
        // The person didn't edit it; keep its place in "recently changed".
        updatedAt: t.updatedAt,
      })
      .where(eq(workoutTemplates.id, t.id));
  }

  for (let after: string | null = null; ; ) {
    const page: { id: string; data: (typeof workoutSessions.$inferSelect)['performanceData'] }[] = await tx
      .select({ id: workoutSessions.id, data: workoutSessions.performanceData })
      .from(workoutSessions)
      .where(and(eq(workoutSessions.userId, userId), after ? gt(workoutSessions.id, after) : undefined))
      .orderBy(asc(workoutSessions.id))
      .limit(BATCH);
    for (const s of page) {
      await tx
        .update(workoutSessions)
        .set({
          performanceData: s.data ? convertWorkoutJson(s.data, toMetric) : s.data,
          totalVolume: massSql(workoutSessions.totalVolume),
        })
        .where(eq(workoutSessions.id, s.id));
    }
    if (page.length < BATCH) break;
    after = page[page.length - 1].id;
  }

  await tx
    .update(setEntries)
    .set({ weight: massSql(setEntries.weight), volume: massSql(setEntries.volume) })
    .where(eq(setEntries.userId, userId));
  await tx.update(monthlyStats).set({ volume: massSql(monthlyStats.volume) }).where(eq(monthlyStats.userId, userId));

  const [stats] = await tx
    .select({ records: userStats.personalRecords })
    .from(userStats)
    .where(eq(userStats.userId, userId));
  if (stats) {
    await tx
      .update(userStats)
      .set({
        totalVolume: massSql(userStats.totalVolume),
        personalRecords: stats.records ? convertRecords(stats.records, toMetric) : stats.records,
      })
      .where(eq(userStats.userId, userId));
  }
  return true;
}
