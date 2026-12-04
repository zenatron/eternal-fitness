import { eq } from 'drizzle-orm';
import { setEntries, workoutSessions } from '@/lib/db/schema';
import { canonicalExerciseKey } from '@/lib/exerciseLookup';
import { performedSetVolume } from '@/lib/volume';
import type { ExercisePerformance, WorkoutSessionData } from '@/types/workout';
import type { Tx } from '@/lib/workout/completion';
import type { DbClient } from '@/lib/achievements';

type Row = typeof setEntries.$inferInsert;

/**
 * The set rows for one session's performance map, in exercise order: the
 * template snapshot's order where it has one, else the map's own.
 */
export function setEntryRows(args: {
  sessionId: string;
  userId: string;
  performedAt: Date;
  performance: Record<string, ExercisePerformance> | null | undefined;
  template?: WorkoutSessionData['templateSnapshot'] | null;
}): Row[] {
  const { sessionId, userId, performedAt, performance, template } = args;
  if (!performance) return [];

  const order = template?.exercises?.map(e => e.id) ?? [];
  const ids = Object.keys(performance).sort((a, b) => {
    const ia = order.indexOf(a), ib = order.indexOf(b);
    return (ia < 0 ? Infinity : ia) - (ib < 0 ? Infinity : ib);
  });

  const rows: Row[] = [];
  ids.forEach((id, exerciseIndex) => {
    const entry = performance[id];
    if (!entry?.exerciseKey) return;
    const perSide = entry.perSide ?? template?.exercises?.find(e => e.id === id)?.perSide ?? false;
    let setIndex = 0;
    for (const set of entry.sets ?? []) {
      if (!set.completed || set.skipped) continue;
      rows.push({
        sessionId, userId, performedAt,
        exerciseKey: canonicalExerciseKey(entry.exerciseKey),
        exerciseIndex,
        setIndex: setIndex++,
        reps: finiteInt(set.actualReps),
        weight: finite(set.actualWeight),
        durationSeconds: finite(set.actualDuration),
        distance: finite(set.actualDistance),
        rpe: finite(set.actualRpe),
        perSide: !!perSide,
        volume: performedSetVolume(set, perSide),
      });
    }
  });
  return rows;
}

/**
 * Rewrites a session's set rows from its stored JSON. Call inside the same
 * transaction that completes or edits the session, so the two never disagree.
 * A session that is not completed has no rows.
 */
export async function syncSetEntries(client: Tx | DbClient, sessionId: string): Promise<number> {
  const [session] = await client
    .select({
      userId: workoutSessions.userId,
      completedAt: workoutSessions.completedAt,
      performanceData: workoutSessions.performanceData,
    })
    .from(workoutSessions)
    .where(eq(workoutSessions.id, sessionId));

  await client.delete(setEntries).where(eq(setEntries.sessionId, sessionId));
  if (!session?.completedAt) return 0;

  const rows = setEntryRows({
    sessionId,
    userId: session.userId,
    performedAt: session.completedAt,
    performance: session.performanceData?.performance,
    template: session.performanceData?.templateSnapshot,
  });
  // Postgres caps a statement at 65,535 parameters; 13 columns a row.
  for (let i = 0; i < rows.length; i += 1000) {
    await client.insert(setEntries).values(rows.slice(i, i + 1000));
  }
  return rows.length;
}

function finite(n: unknown): number | null {
  return typeof n === 'number' && Number.isFinite(n) ? n : null;
}

function finiteInt(n: unknown): number | null {
  const v = finite(n);
  return v === null ? null : Math.round(v);
}
