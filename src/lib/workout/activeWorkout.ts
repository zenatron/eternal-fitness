import { and, eq } from 'drizzle-orm';
import { activeWorkouts } from '@/lib/db/schema';
import type { DbClient } from '@/lib/achievements';
import type { ActiveWorkoutSessionData } from '@/types/workout';

/**
 * Every read and write of the workout in progress. See schema › activeWorkouts.
 */
export interface ActiveWorkout {
  templateId: string;
  data: ActiveWorkoutSessionData;
  startedAt: Date;
  version: number;
}

export async function getActiveWorkout(client: DbClient, userId: string): Promise<ActiveWorkout | null> {
  const [row] = await client
    .select({
      templateId: activeWorkouts.templateId,
      data: activeWorkouts.data,
      startedAt: activeWorkouts.startedAt,
      version: activeWorkouts.version,
    })
    .from(activeWorkouts)
    .where(eq(activeWorkouts.userId, userId));
  return row ?? null;
}

/**
 * Starts a workout unless one is already running. The primary key decides a
 * race between two devices: exactly one insert lands. Returns whether this
 * one did.
 */
export async function startActiveWorkout(
  client: DbClient,
  userId: string,
  templateId: string,
  data: ActiveWorkoutSessionData,
  startedAt: Date,
): Promise<boolean> {
  const inserted = await client
    .insert(activeWorkouts)
    .values({ userId, templateId, data, startedAt, version: data.version ?? 1 })
    .onConflictDoNothing({ target: activeWorkouts.userId })
    .returning({ userId: activeWorkouts.userId });
  return inserted.length > 0;
}

/**
 * Replaces the data if the stored version is still `expected`: exactly one
 * of two racing writers wins, the other gets false. Bumps the version.
 */
export async function updateActiveWorkout(
  client: DbClient,
  userId: string,
  expected: number,
  data: ActiveWorkoutSessionData,
): Promise<boolean> {
  const updated = await client
    .update(activeWorkouts)
    .set({ data: { ...data, version: expected + 1 }, version: expected + 1 })
    .where(and(eq(activeWorkouts.userId, userId), eq(activeWorkouts.version, expected)))
    .returning({ userId: activeWorkouts.userId });
  return updated.length > 0;
}

/** Writes the workout whatever is there (recovery, best-effort beacons). */
export async function putActiveWorkout(
  client: DbClient,
  userId: string,
  templateId: string,
  data: ActiveWorkoutSessionData,
  startedAt: Date,
): Promise<void> {
  const version = data.version ?? 1;
  await client
    .insert(activeWorkouts)
    .values({ userId, templateId, data, startedAt, version })
    .onConflictDoUpdate({ target: activeWorkouts.userId, set: { templateId, data, startedAt, version } });
}

/** Given `startedAt`, clears only the workout that began then. */
export async function clearActiveWorkout(client: DbClient, userId: string, startedAt?: Date): Promise<void> {
  await client
    .delete(activeWorkouts)
    .where(and(eq(activeWorkouts.userId, userId), startedAt ? eq(activeWorkouts.startedAt, startedAt) : undefined));
}

/** Whether two starts are the same workout's: clients may round to a second. */
export function isSameStart(a: Date, b: Date): boolean {
  return Math.abs(a.getTime() - b.getTime()) <= 1000;
}
