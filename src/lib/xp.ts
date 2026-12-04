import { db } from '@/lib/db';
import { eq, sql } from 'drizzle-orm';
import { users, workoutSessions } from '@/lib/db/schema';
import type { PRUpdate } from '@/types/personalRecords';
import type { DbClient } from '@/lib/achievements';

/** Flat award for finishing a workout at all. */
export const XP_PER_WORKOUT = 100;
/** Per completed set, so a full session is worth more than a token one. */
export const XP_PER_SET = 10;
/** Sets past this earn nothing more: junk volume is not the goal. */
export const MAX_XP_SETS = 25;
/** Per exercise that beat one of its own bests during the workout. */
export const XP_PER_RECORD = 25;
/** Exercises past this earn nothing more for records. */
export const MAX_XP_RECORDS = 4;

/**
 * How many exercises earn record XP: those that beat a best they already had.
 *
 * One per exercise, however many of its records fell: a heavier set usually
 * breaks the weight, volume and estimated-1RM records together, and counting
 * all three paid three times for one lift. A baseline (the first time an
 * exercise is ever logged) beats nothing, so it earns nothing; counting those
 * put a brand-new account two ranks up after its first workout.
 */
export function recordsEarningXP(newPRs: Pick<PRUpdate, 'exerciseName' | 'baseline'>[]): number {
  return new Set(newPRs.filter(pr => !pr.baseline).map(pr => pr.exerciseName)).size;
}

/**
 * XP for one completed workout.
 *
 * Split out from the database write below so it can be tested directly — this
 * feeds the level shown on the profile, and an error here is not self-correcting:
 * points accumulate, so a wrong award stays wrong until someone runs a repair
 * script over the whole table.
 */
export function calculateWorkoutXP(options: { records: number; completedSets?: number }): number {
  // Guards against a negative or non-finite count reaching the SQL update and
  // silently *removing* points.
  const count = (n: number | undefined, max: number) =>
    Number.isFinite(n) ? Math.min(max, Math.max(0, Math.floor(n as number))) : 0;
  const records = count(options.records, MAX_XP_RECORDS);
  const sets = count(options.completedSets, MAX_XP_SETS);
  return XP_PER_WORKOUT + sets * XP_PER_SET + records * XP_PER_RECORD;
}

/**
 * What a session completed before December 2026 was awarded: 50 for each
 * record, every record type counted, up to five. Sessions from then carry no
 * stored award, so deleting one takes back this.
 */
export function legacyWorkoutXP(options: { newPRs: number; completedSets?: number }): number {
  const count = (n: number | undefined, max: number) =>
    Number.isFinite(n) ? Math.min(max, Math.max(0, Math.floor(n as number))) : 0;
  return XP_PER_WORKOUT + count(options.completedSets, MAX_XP_SETS) * XP_PER_SET + count(options.newPRs, 5) * 50;
}

/**
 * Adds a workout's XP to the user and stores it on the session, so deleting
 * the session later takes back exactly this, whatever the rates are by then.
 */
export async function awardWorkoutXP(
  userId: string,
  sessionId: string,
  options: { newPRs: Pick<PRUpdate, 'exerciseName' | 'baseline'>[]; completedSets?: number },
  client: DbClient = db,
): Promise<number> {
  const xp = calculateWorkoutXP({ records: recordsEarningXP(options.newPRs), completedSets: options.completedSets });

  if (xp > 0) {
    await client
      .update(users)
      .set({ points: sql`${users.points} + ${xp}` })
      .where(sql`${users.id} = ${userId}`);
  }
  await client.update(workoutSessions).set({ xpAwarded: xp }).where(eq(workoutSessions.id, sessionId));

  return xp;
}
