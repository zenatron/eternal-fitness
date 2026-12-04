import { db } from '@/lib/db';
import { sql } from 'drizzle-orm';
import { users } from '@/lib/db/schema';

/** Flat award for finishing a workout at all. */
export const XP_PER_WORKOUT = 100;
/** Per completed set, so a full session is worth more than a token one. */
export const XP_PER_SET = 10;
/** Sets past this earn nothing more: junk volume is not the goal. */
export const MAX_XP_SETS = 25;
/** Additional award per personal record set during it. */
export const XP_PER_PR = 50;
/** Records past this earn nothing more, so a first week of "records" can't flood the curve. */
export const MAX_XP_PRS = 5;

/**
 * XP for one completed workout.
 *
 * Split out from the database write below so it can be tested directly — this
 * feeds the level shown on the profile, and an error here is not self-correcting:
 * points accumulate, so a wrong award stays wrong until someone runs a repair
 * script over the whole table.
 */
export function calculateWorkoutXP(options: { newPRs: number; completedSets?: number }): number {
  // Guards against a negative or non-finite count reaching the SQL update and
  // silently *removing* points.
  const count = (n: number | undefined, max: number) =>
    Number.isFinite(n) ? Math.min(max, Math.max(0, Math.floor(n as number))) : 0;
  const prs = count(options.newPRs, MAX_XP_PRS);
  const sets = count(options.completedSets, MAX_XP_SETS);
  return XP_PER_WORKOUT + sets * XP_PER_SET + prs * XP_PER_PR;
}

export async function awardWorkoutXP(
  userId: string,
  options: { newPRs: number; completedSets?: number },
): Promise<number> {
  const xp = calculateWorkoutXP(options);

  if (xp > 0) {
    await db
      .update(users)
      .set({ points: sql`${users.points} + ${xp}` })
      .where(sql`${users.id} = ${userId}`);
  }

  return xp;
}
