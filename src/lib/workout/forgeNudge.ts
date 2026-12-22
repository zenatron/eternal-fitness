import { and, eq, gt, inArray, isNotNull, or, sql } from 'drizzle-orm';
import { db } from '@/lib/db';
import { apnsRegistrations, pushSubscriptions, users, userStats, workoutSessions } from '@/lib/db/schema';
import { computeStreakFromDates, FORGE } from '@/lib/workout/completion';
import { resolveTimeZone } from '@/utils/datetime';
import { isPushConfigured, sendPushToUser, type PushPayload } from '@/lib/push';

/**
 * A warning a few hours before the forge goes out.
 *
 * The forge only cools between workouts, so when it will drop below lit is
 * known in advance. Once it is within WINDOW_HOURS, and only between 7am and
 * 10pm where the person is, one notification says so. A forge set to go out
 * at 3am gets its warning the evening before; one going out at 8am gets it
 * at 7.
 */
export const WINDOW_HOURS = 6;
const QUIET_FROM = 22;
const QUIET_UNTIL = 7;

export function localHour(at: Date, timeZone: string): number {
  return Number(new Intl.DateTimeFormat('en-US', { timeZone, hour: 'numeric', hourCycle: 'h23' }).format(at));
}

export interface NudgeDecision {
  payload: PushPayload;
  coolsAt: Date;
}

/** What to send this person now, if anything. Pure; the job below feeds it. */
export function forgeNudgeFor(args: {
  completions: Date[];
  timeZone: string;
  now: Date;
  alreadyNudgedFor: Date | null;
}): NudgeDecision | null {
  const { completions, timeZone, now, alreadyNudgedFor } = args;
  const forge = computeStreakFromDates(completions, timeZone, 0, now);
  if (!forge.coolsAt || forge.currentStreak === 0) return null;

  const hoursLeft = (forge.coolsAt.getTime() - now.getTime()) / 3_600_000;
  if (hoursLeft <= 0 || hoursLeft > WINDOW_HOURS) return null;

  const hour = localHour(now, timeZone);
  if (hour >= QUIET_FROM || hour < QUIET_UNTIL) return null;

  // The same history gives the same coolsAt to the millisecond; a workout
  // since moves it, and that cooling gets its own warning.
  if (alreadyNudgedFor && Math.abs(alreadyNudgedFor.getTime() - forge.coolsAt.getTime()) < 60_000) return null;

  const hours = Math.max(1, Math.round(hoursLeft));
  const days = forge.currentStreak;
  return {
    coolsAt: forge.coolsAt,
    payload: {
      title: 'Your forge is cooling',
      body: `Lit ${days} ${days === 1 ? 'day' : 'days'}. It goes out in about ${hours} ${hours === 1 ? 'hour' : 'hours'} unless you train.`,
      tag: 'forge',
      url: '/',
    },
  };
}

/** Arbitrary but fixed: one key for "a nudge run is in progress". */
const LOCK_KEY = 482_910_337;

/**
 * One pass over everyone who could be warned: someone with a device to reach
 * and a workout recent enough for the forge to still be lit. Returns how many
 * were nudged. Safe to run from several server processes at once: a Postgres
 * advisory lock lets one through.
 */
export async function runForgeNudges(now = new Date()): Promise<number> {
  if (!isPushConfigured()) return 0;

  // Decided and marked in one short transaction, sent after it commits: a slow
  // push service must not hold a database connection and the lock with it.
  // Marked before sending: a delivery failure costs one nudge, a crash
  // mid-send can't cause a second.
  const due = await db.transaction(async (tx) => {
    const none: { userId: string; payload: PushPayload }[] = [];
    const [{ locked }] = await tx.execute<{ locked: boolean }>(sql`SELECT pg_try_advisory_xact_lock(${LOCK_KEY}) AS locked`);
    if (!locked) return none;

    // A single workout keeps the forge lit about 3.4 days; nothing older can matter.
    const litHorizon = new Date(now.getTime() - FORGE.halfLifeHours * 3_600_000 * Math.log2(1 / FORGE.lit) - 86_400_000);
    const candidates = await tx
      .select({ userId: users.id, timeZone: users.timeZone, nudgedFor: userStats.forgeNudgedFor })
      .from(users)
      .innerJoin(userStats, eq(userStats.userId, users.id))
      .where(and(
        gt(userStats.lastWorkoutAt, litHorizon),
        or(
          sql`EXISTS (SELECT 1 FROM ${apnsRegistrations} WHERE ${apnsRegistrations.userId} = ${users.id})`,
          sql`EXISTS (SELECT 1 FROM ${pushSubscriptions} WHERE ${pushSubscriptions.userId} = ${users.id})`,
        ),
      ));
    if (candidates.length === 0) return none;

    const rows = await tx
      .select({ userId: workoutSessions.userId, completedAt: workoutSessions.completedAt })
      .from(workoutSessions)
      .where(and(
        inArray(workoutSessions.userId, candidates.map(c => c.userId)),
        isNotNull(workoutSessions.completedAt),
      ));
    const byUser = new Map<string, Date[]>();
    for (const r of rows) {
      const list = byUser.get(r.userId) ?? [];
      list.push(r.completedAt!);
      byUser.set(r.userId, list);
    }

    const due = none;
    for (const c of candidates) {
      const decision = forgeNudgeFor({
        completions: byUser.get(c.userId) ?? [],
        timeZone: resolveTimeZone(c.timeZone),
        now,
        alreadyNudgedFor: c.nudgedFor,
      });
      if (!decision) continue;
      await tx.update(userStats).set({ forgeNudgedFor: decision.coolsAt }).where(eq(userStats.userId, c.userId));
      due.push({ userId: c.userId, payload: decision.payload });
    }
    return due;
  });

  let nudged = 0;
  for (const { userId, payload } of due) {
    const result = await sendPushToUser(userId, payload).catch((error) => {
      console.error('Forge nudge failed:', error);
      return null;
    });
    if (result && result.sent > 0) nudged++;
  }
  return nudged;
}
