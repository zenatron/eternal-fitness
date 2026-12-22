import { and, eq, gt, inArray, isNotNull } from 'drizzle-orm';
import { db } from '@/lib/db';
import { users, workoutReactions, workoutSessions } from '@/lib/db/schema';
import type { PushPayload } from '@/lib/push';

export const REACTIONS = ['fire', 'strong', 'clap'] as const;
export type ReactionKind = (typeof REACTIONS)[number];

const EMOJI: Record<ReactionKind, string> = { fire: '🔥', strong: '💪', clap: '👏' };

/** Only what Crew shows can be cheered: a finished workout from the last week. */
export const REACTION_WINDOW_MS = 7 * 24 * 60 * 60 * 1000;

export interface Reaction {
  userId: string;
  name: string;
  kind: ReactionKind;
}

export type ReactResult =
  | { status: 'not-found' }
  | { status: 'own' }
  | { status: 'ok'; notify: { userId: string; payload: PushPayload } | null };

/** Adds or changes one person's cheer. `notify` is set the first time only. */
export async function react(userId: string, sessionId: string, kind: ReactionKind, now = new Date()): Promise<ReactResult> {
  const [session] = await db
    .select({ ownerId: workoutSessions.userId })
    .from(workoutSessions)
    .where(and(
      eq(workoutSessions.id, sessionId),
      isNotNull(workoutSessions.completedAt),
      gt(workoutSessions.completedAt, new Date(now.getTime() - REACTION_WINDOW_MS)),
    ));
  if (!session) return { status: 'not-found' };
  if (session.ownerId === userId) return { status: 'own' };

  const added = await db
    .insert(workoutReactions)
    .values({ sessionId, userId, kind })
    .onConflictDoNothing()
    .returning({ sessionId: workoutReactions.sessionId });
  if (added.length === 0) {
    await db
      .update(workoutReactions)
      .set({ kind })
      .where(and(eq(workoutReactions.sessionId, sessionId), eq(workoutReactions.userId, userId)));
    return { status: 'ok', notify: null };
  }

  const [me] = await db.select({ name: users.name }).from(users).where(eq(users.id, userId));
  return {
    status: 'ok',
    notify: {
      userId: session.ownerId,
      payload: {
        title: `${me?.name || 'Someone'} cheered your workout ${EMOJI[kind]}`,
        body: 'See who else is training in Crew.',
        // One per workout and person, so taking it back and cheering again
        // replaces the notification instead of adding another.
        tag: `reaction-${sessionId}-${userId}`,
        url: '/leaderboard',
      },
    },
  };
}

export async function unreact(userId: string, sessionId: string): Promise<void> {
  await db
    .delete(workoutReactions)
    .where(and(eq(workoutReactions.sessionId, sessionId), eq(workoutReactions.userId, userId)));
}

/** Cheers for each of these workouts, oldest first. */
export async function reactionsFor(sessionIds: string[]): Promise<Map<string, Reaction[]>> {
  const out = new Map<string, Reaction[]>();
  if (sessionIds.length === 0) return out;
  const rows = await db
    .select({
      sessionId: workoutReactions.sessionId,
      userId: workoutReactions.userId,
      name: users.name,
      kind: workoutReactions.kind,
    })
    .from(workoutReactions)
    .innerJoin(users, eq(users.id, workoutReactions.userId))
    .where(inArray(workoutReactions.sessionId, sessionIds))
    .orderBy(workoutReactions.createdAt);
  for (const { sessionId, name, kind, userId } of rows) {
    const list = out.get(sessionId) ?? [];
    list.push({ userId, name: name || 'Someone', kind: kind as ReactionKind });
    out.set(sessionId, list);
  }
  return out;
}
