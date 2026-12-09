import { and, eq, inArray, isNotNull } from 'drizzle-orm';
import { z } from 'zod';
import { workoutSessions } from '@/lib/db/schema';
import type { db as Db } from '@/lib/db';
import { cleanHealthMetrics, healthMetricsSchema } from '@/lib/workout/healthMetrics';

/**
 * Links between Eternal sessions and Apple Health workouts.
 *
 * The phone decides what matches (it can read Health; the server can't) and
 * sends the pairs here. The server keeps each Health workout on at most one
 * session, so a backfill run twice, or two phones linking at once, can't
 * attach one Watch workout's calories to two sessions.
 */

export const healthLinkSchema = z.object({
  sessionId: z.string().uuid(),
  /** HKWorkout UUID. */
  workoutId: z.string().min(1).max(64),
  source: z.string().max(120).optional(),
  activeCalories: z.number().nonnegative().max(20000).nullable().optional(),
  avgHeartRate: z.number().positive().max(260).nullable().optional(),
  maxHeartRate: z.number().positive().max(260).nullable().optional(),
  metrics: healthMetricsSchema.nullable().optional(),
});

export type HealthLink = z.infer<typeof healthLinkSchema>;

export type HealthLinkResult =
  | { sessionId: string; status: 'linked' }
  | { sessionId: string; status: 'conflict'; linkedTo: string }
  | { sessionId: string; status: 'notFound' };

type Tx = Parameters<Parameters<typeof Db.transaction>[0]>[0];

export async function applyHealthLinks(
  database: typeof Db,
  userId: string,
  links: HealthLink[],
): Promise<HealthLinkResult[]> {
  return database.transaction(async (tx: Tx) => {
    const sessionIds = [...new Set(links.map(l => l.sessionId))];
    const workoutIds = [...new Set(links.map(l => l.workoutId))];
    const owned = await tx
      .select({ id: workoutSessions.id })
      .from(workoutSessions)
      .where(and(eq(workoutSessions.userId, userId), inArray(workoutSessions.id, sessionIds)));
    const ownedIds = new Set(owned.map(r => r.id));
    // Who holds each Health workout now.
    const holders = await tx
      .select({ id: workoutSessions.id, workoutId: workoutSessions.healthWorkoutId })
      .from(workoutSessions)
      .where(and(
        eq(workoutSessions.userId, userId),
        isNotNull(workoutSessions.healthWorkoutId),
        inArray(workoutSessions.healthWorkoutId, workoutIds),
      ));
    const holder = new Map(holders.map(h => [h.workoutId!, h.id]));

    const results: HealthLinkResult[] = [];
    for (const link of links) {
      if (!ownedIds.has(link.sessionId)) {
        results.push({ sessionId: link.sessionId, status: 'notFound' });
        continue;
      }
      const current = holder.get(link.workoutId);
      if (current && current !== link.sessionId) {
        results.push({ sessionId: link.sessionId, status: 'conflict', linkedTo: current });
        continue;
      }
      // A session relinked to a different workout frees its old one.
      for (const [w, s] of holder) if (s === link.sessionId) holder.delete(w);
      await tx
        .update(workoutSessions)
        .set({
          healthWorkoutId: link.workoutId,
          healthSource: link.source ?? null,
          activeCalories: link.activeCalories ?? null,
          avgHeartRate: link.avgHeartRate ?? null,
          maxHeartRate: link.maxHeartRate ?? null,
          healthMetrics: cleanHealthMetrics(link.metrics),
        })
        .where(and(eq(workoutSessions.id, link.sessionId), eq(workoutSessions.userId, userId)));
      holder.set(link.workoutId, link.sessionId);
      results.push({ sessionId: link.sessionId, status: 'linked' });
    }
    return results;
  });
}

export async function clearHealthLink(database: typeof Db, userId: string, sessionId: string): Promise<boolean> {
  const rows = await database
    .update(workoutSessions)
    .set({ healthWorkoutId: null, healthSource: null, activeCalories: null, avgHeartRate: null, maxHeartRate: null, healthMetrics: null })
    .where(and(eq(workoutSessions.id, sessionId), eq(workoutSessions.userId, userId)))
    .returning({ id: workoutSessions.id });
  return rows.length > 0;
}
