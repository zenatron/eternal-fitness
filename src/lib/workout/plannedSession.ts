import { and, asc, eq, gte, isNull, lt } from 'drizzle-orm';
import { workoutSessions } from '@/lib/db/schema';
import type { DbClient } from '@/lib/achievements';
import { addDays, dayKeyOf, startOfDayInZone } from '@/utils/datetime';

/**
 * Takes a workout off the schedule once it has been done: the earliest one
 * planned from this template for the same day. Returns when it was planned and
 * its notes, for the finished session to keep, or null when none was.
 */
export async function takePlannedSession(
  tx: DbClient,
  args: { userId: string; templateId: string; completedAt: Date; timeZone: string },
): Promise<{ scheduledAt: Date | null; notes: string | null } | null> {
  const day = dayKeyOf(args.completedAt, args.timeZone);
  const [planned] = await tx
    .select({ id: workoutSessions.id, scheduledAt: workoutSessions.scheduledAt, notes: workoutSessions.notes })
    .from(workoutSessions)
    .where(and(
      eq(workoutSessions.userId, args.userId),
      eq(workoutSessions.workoutTemplateId, args.templateId),
      isNull(workoutSessions.completedAt),
      gte(workoutSessions.scheduledAt, startOfDayInZone(day, args.timeZone)),
      lt(workoutSessions.scheduledAt, startOfDayInZone(addDays(day, 1), args.timeZone)),
    ))
    .orderBy(asc(workoutSessions.scheduledAt))
    .limit(1);
  if (!planned) return null;
  await tx.delete(workoutSessions).where(eq(workoutSessions.id, planned.id));
  return { scheduledAt: planned.scheduledAt, notes: planned.notes };
}
