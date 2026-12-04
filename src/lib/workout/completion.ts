import { and, desc, eq, isNotNull, sql } from 'drizzle-orm';
import { db } from '@/lib/db';
import { activeWorkouts, monthlyStats, userStats, workoutSessions } from '@/lib/db/schema';
import { addDays, dayKeyOf, daysBetween, monthOf, startOfDayInZone, todayKey } from '@/utils/datetime';

/**
 * The bookkeeping that happens when a workout is finished.
 *
 * There are two ways to finish one — completing a live session
 * (`/api/session/active/complete`) and logging one after the fact
 * (`/api/session/log`) — and both used to carry their own copy of this: streak
 * calculation, the `userStats` write, the `monthlyStats` upsert. Around 150
 * lines each, written months apart.
 *
 * They had already drifted. The live path incremented `userStats.totalSets` and
 * `totalExercises`; the logging path computed both values, wrote them onto the
 * session row, and then never added them to the lifetime totals. Every
 * retroactively logged workout was therefore invisible to the "Total Sets"
 * figure on the profile. That is the failure mode this module exists to prevent:
 * one writer, so a column cannot be updated on one path and forgotten on the
 * other.
 *
 * The routes still differ where they genuinely differ — the live path clears the
 * active-workout fields and is idempotency-keyed, the logging path builds its
 * performance data from a template. What they share is below.
 */

/** The drizzle transaction handle, as handed to `db.transaction(async (tx) => …)`. */
export type Tx = Parameters<Parameters<typeof db.transaction>[0]>[0];

export interface WorkoutTotals {
  totalVolume: number;
  /**
   * Sets actually performed, excluding skipped ones.
   *
   * The two paths disagreed here too: the live path added every set in the
   * session including those explicitly marked skipped, while the logging path
   * recorded only completed ones. Completed is the honest reading — a skipped
   * set is work the user declined to do — and it is what both screens already
   * show in their own summaries, so this makes the stored number match what the
   * user was told they did.
   */
  totalSets: number;
  totalExercises: number;
}

export interface StreakResult {
  /**
   * Days the forge has stayed lit, counting back from today; 0 when it is out.
   * Rest days inside a lit run count — see FORGE below.
   */
  currentStreak: number;
  /** The longest lit run anywhere in the history, in days. */
  longestStreak: number;
  /** Null when no completed sessions remain (e.g. after deleting the last one). */
  lastWorkoutAt: Date | null;
  /** The forge's heat now, 0…1. Lit at FORGE.lit and above. */
  heat: number;
  /** When the forge drops below lit with no more training; null when already out. */
  coolsAt: Date | null;
}

/**
 * The streak is a forge temperature, not a run of consecutive days.
 *
 * A daily streak broke on every rest day, while the recovery map on the same
 * screen told people to rest: the app punished exactly what it recommended.
 * Instead each workout stokes the forge and the heat decays exponentially —
 * the same half-life model the recovery map uses for muscles. The streak is
 * how many days in a row the forge stayed lit.
 *
 * With these numbers a full forge stays lit for about five days, so two or
 * more sessions a week keep it going indefinitely, a planned rest day or a
 * long weekend never breaks it, and a week off puts it out. One workout from
 * cold lights it for about three and a half days.
 */
export const FORGE = {
  /** Heat each workout adds, capped at 1. */
  stoke: 0.6,
  /** Hours for the heat to halve. */
  halfLifeHours: 52,
  /** At or above this the forge is lit. */
  lit: 0.2,
} as const;

const HOUR_MS = 60 * 60 * 1000;

function decay(heat: number, ms: number): number {
  return ms <= 0 ? heat : heat * Math.pow(2, -ms / HOUR_MS / FORGE.halfLifeHours);
}

/**
 * The forge's heat at `at`, from workouts sorted oldest first. Workouts after
 * `at` are ignored.
 */
export function forgeHeatAt(sortedAscending: Date[], at: Date): number {
  let heat = 0;
  let last: number | null = null;
  for (const d of sortedAscending) {
    const t = d.getTime();
    if (t > at.getTime()) break;
    heat = Math.min(1, (last === null ? 0 : decay(heat, t - last)) + FORGE.stoke);
    last = t;
  }
  return last === null ? 0 : decay(heat, at.getTime() - last);
}

/**
 * Recomputes the streak from the user's full session history.
 *
 * Must be called *after* the new session row is inserted, so the workout being
 * recorded is included. Recomputed rather than incremented: a workout logged
 * into the past can bridge a gap behind the most recent one.
 */
export async function computeStreakFromHistory(
  tx: Tx,
  userId: string,
  timeZone: string,
  existingLongestStreak = 0
): Promise<StreakResult> {
  const sessions = await tx
    .select({ completedAt: workoutSessions.completedAt })
    .from(workoutSessions)
    .where(and(eq(workoutSessions.userId, userId), isNotNull(workoutSessions.completedAt)))
    .orderBy(desc(workoutSessions.completedAt));

  return computeStreakFromDates(
    sessions.map((s) => s.completedAt!),
    timeZone,
    existingLongestStreak
  );
}

/**
 * The forge rules, separated from the query so they can be tested against a
 * list of dates. `completionDates` need not be sorted; `now` is injectable.
 *
 * A calendar day (in the user's zone) is lit when the heat at its end — or
 * now, for today — is at or above FORGE.lit. Today counts as lit while the
 * forge still is, so the figure never drops at midnight just because today's
 * workout hasn't happened yet.
 */
export function computeStreakFromDates(
  completionDates: Date[],
  timeZone: string,
  existingLongestStreak = 0,
  now: Date = new Date()
): StreakResult {
  const sorted = completionDates
    .filter((d) => d.getTime() <= now.getTime())
    .sort((a, b) => a.getTime() - b.getTime());
  if (sorted.length === 0) {
    return { currentStreak: 0, longestStreak: existingLongestStreak, lastWorkoutAt: null, heat: 0, coolsAt: null };
  }

  const today = todayKey(timeZone, now);
  let day = dayKeyOf(sorted[0], timeZone);
  let run = 0;
  let longestRun = 0;
  let current = 0;

  // One forward pass: a pointer into the workouts, the heat just after the
  // last one passed, and when that was.
  let next = 0;
  let heatAfter = 0;
  let lastAt: number | null = null;
  while (daysBetween(day, today) >= 0) {
    const end = day === today ? now : startOfDayInZone(addDays(day, 1), timeZone);
    while (next < sorted.length && sorted[next].getTime() <= end.getTime()) {
      const t = sorted[next].getTime();
      heatAfter = Math.min(1, (lastAt === null ? 0 : decay(heatAfter, t - lastAt)) + FORGE.stoke);
      lastAt = t;
      next++;
    }
    const lit = lastAt !== null && decay(heatAfter, end.getTime() - lastAt) >= FORGE.lit;
    run = lit ? run + 1 : 0;
    longestRun = Math.max(longestRun, run);
    if (day === today) current = run;
    day = addDays(day, 1);
  }

  const heat = forgeHeatAt(sorted, now);
  // Solve heat · 2^(−h/halfLife) = lit for h.
  const coolsAt =
    heat >= FORGE.lit
      ? new Date(now.getTime() + Math.log2(heat / FORGE.lit) * FORGE.halfLifeHours * HOUR_MS)
      : null;

  return {
    currentStreak: current,
    longestStreak: Math.max(longestRun, existingLongestStreak),
    lastWorkoutAt: sorted[sorted.length - 1],
    heat,
    coolsAt,
  };
}

/** Reads the streak fields the recompute needs as a baseline. */
export async function getStreakBaseline(tx: Tx, userId: string): Promise<number> {
  const [stats] = await tx
    .select({ longestStreak: userStats.longestStreak })
    .from(userStats)
    .where(eq(userStats.userId, userId));

  return stats?.longestStreak ?? 0;
}

interface RecordCompletionArgs {
  userId: string;
  totals: WorkoutTotals;
  /** Seconds. Converted to the fractional hours `userStats` stores. */
  durationSeconds: number;
  /** When the workout finished — which month it lands in, not today's month. */
  completionTime: Date;
  /** The user's IANA zone, deciding which calendar month `completionTime` falls in. */
  timeZone: string;
  streak: StreakResult;
  /**
   * Set by the live path, which must release the in-progress workout in the same
   * transaction that records it. The logging path has no active session.
   */
  clearActiveWorkout?: boolean;
}

/**
 * Removes one finished workout from the user's lifetime and monthly totals —
 * the exact inverse of `recordWorkoutCompletion` below.
 *
 * Shared by session deletion and template deletion. Template deletion used to
 * delete its sessions' rows without unwinding any of this, permanently
 * inflating lifetime totals, monthly buckets and streaks — the failure mode the
 * session-delete path already documents. Streaks are *not* touched here: the
 * caller must recompute them from history once every row is gone.
 */
export async function unwindWorkoutCompletion(
  tx: Tx,
  { userId, totals, durationSeconds, completionTime, timeZone }: Omit<RecordCompletionArgs, 'streak' | 'clearActiveWorkout'>
): Promise<void> {
  const trainingHours = durationSeconds > 0 ? durationSeconds / 3600 : 0;

  await tx
    .update(userStats)
    .set({
      totalWorkouts: sql`GREATEST(0, ${userStats.totalWorkouts} - 1)`,
      totalVolume: sql`GREATEST(0, ${userStats.totalVolume} - ${totals.totalVolume})`,
      totalSets: sql`GREATEST(0, ${userStats.totalSets} - ${totals.totalSets})`,
      totalExercises: sql`GREATEST(0, ${userStats.totalExercises} - ${totals.totalExercises})`,
      totalTrainingHours: sql`GREATEST(0, ${userStats.totalTrainingHours} - ${trainingHours})`,
    })
    .where(eq(userStats.userId, userId));

  const { year, month } = monthOf(dayKeyOf(completionTime, timeZone));

  await tx
    .update(monthlyStats)
    .set({
      workoutsCount: sql`GREATEST(0, ${monthlyStats.workoutsCount} - 1)`,
      volume: sql`GREATEST(0, ${monthlyStats.volume} - ${totals.totalVolume})`,
      trainingHours: sql`GREATEST(0, ${monthlyStats.trainingHours} - ${trainingHours})`,
    })
    .where(and(
      eq(monthlyStats.userId, userId),
      eq(monthlyStats.year, year),
      eq(monthlyStats.month, month),
    ));
}

/**
 * Adds one finished workout to the user's lifetime and monthly totals.
 *
 * An upsert rather than an update: the logging path can be the very first thing
 * a user does, before any `userStats` row exists. The live path always has one
 * (it is where the active workout was stored), so the insert branch is simply
 * never taken there.
 */
export async function recordWorkoutCompletion(
  tx: Tx,
  { userId, totals, durationSeconds, completionTime, timeZone, streak, clearActiveWorkout }: RecordCompletionArgs
): Promise<void> {
  const trainingHours = durationSeconds > 0 ? durationSeconds / 3600 : 0;

  if (clearActiveWorkout) await tx.delete(activeWorkouts).where(eq(activeWorkouts.userId, userId));

  await tx
    .insert(userStats)
    .values({
      userId,
      totalWorkouts: 1,
      totalVolume: totals.totalVolume,
      totalSets: totals.totalSets,
      totalExercises: totals.totalExercises,
      totalTrainingHours: trainingHours,
      lastWorkoutAt: streak.lastWorkoutAt,
      currentStreak: streak.currentStreak,
      longestStreak: streak.longestStreak,
    })
    .onConflictDoUpdate({
      target: userStats.userId,
      set: {
        totalWorkouts: sql`${userStats.totalWorkouts} + 1`,
        totalVolume: sql`${userStats.totalVolume} + ${totals.totalVolume}`,
        totalSets: sql`${userStats.totalSets} + ${totals.totalSets}`,
        totalExercises: sql`${userStats.totalExercises} + ${totals.totalExercises}`,
        totalTrainingHours: sql`${userStats.totalTrainingHours} + ${trainingHours}`,
        lastWorkoutAt: streak.lastWorkoutAt,
        currentStreak: streak.currentStreak,
        longestStreak: streak.longestStreak,
      },
    });

  /*
   * `getFullYear()/getMonth()` read the process zone, which is UTC in the
   * production container. A workout finished at 8pm on January 31st in New York
   * is already February 1st in UTC, so it was credited to the wrong month — and
   * every month boundary shifted the same way for anyone west of Greenwich.
   */
  const { year, month } = monthOf(dayKeyOf(completionTime, timeZone));

  await tx
    .insert(monthlyStats)
    .values({
      userId,
      year,
      month,
      workoutsCount: 1,
      volume: totals.totalVolume,
      trainingHours,
    })
    .onConflictDoUpdate({
      target: [monthlyStats.userId, monthlyStats.year, monthlyStats.month],
      set: {
        workoutsCount: sql`${monthlyStats.workoutsCount} + 1`,
        volume: sql`${monthlyStats.volume} + ${totals.totalVolume}`,
        trainingHours: sql`${monthlyStats.trainingHours} + ${trainingHours}`,
      },
    });
}
