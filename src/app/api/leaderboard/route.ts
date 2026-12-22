import { errorResponse, successResponse } from '@/lib/api/response';
import { getUserId } from '@/lib/auth';
import { db } from '@/lib/db';
import { users, userStats, workoutSessions } from '@/lib/db/schema';
import { and, eq, desc, gt, gte, inArray, isNotNull, count } from 'drizzle-orm';
import { reactionsFor } from '@/lib/reactions';
import { getLevel } from '@/utils/levels';

export async function GET() {
  try {
    const userId = await getUserId();
    if (!userId) {
      return errorResponse('Unauthorized', 401);
    }

    const allUsers = await db
      .select({
        id: users.id,
        name: users.name,
        points: users.points,
        totalWorkouts: userStats.totalWorkouts,
      })
      .from(users)
      .leftJoin(userStats, eq(users.id, userStats.userId))
      .where(isNotNull(userStats.totalWorkouts))
      .orderBy(desc(users.points))
      .limit(50);

    const leaderboard = allUsers.map((u, i) => ({
      rank: i + 1,
      userId: u.id,
      name: u.name || 'Anonymous',
      points: u.points || 0,
      level: getLevel(u.points || 0),
      totalWorkouts: u.totalWorkouts || 0,
      isCurrentUser: u.id === userId,
    }));

    /*
     * Beyond the top 50 the current user used to vanish: no row and a null
     * rank, on a server where the crew is the whole point. Their real rank is
     * one more than the number of people with more XP, and the iOS card also
     * names whoever is just ahead, so both rows are appended.
     */
    if (!leaderboard.some(u => u.isCurrentUser)) {
      const [me] = await db
        .select({ name: users.name, points: users.points, totalWorkouts: userStats.totalWorkouts })
        .from(users)
        .innerJoin(userStats, eq(users.id, userStats.userId))
        .where(eq(users.id, userId));
      if (me) {
        const [{ ahead }] = await db
          .select({ ahead: count() })
          .from(users)
          .innerJoin(userStats, eq(users.id, userStats.userId))
          .where(gt(users.points, me.points));
        const rank = ahead + 1;
        const [next] = await db
          .select({ id: users.id, name: users.name, points: users.points, totalWorkouts: userStats.totalWorkouts })
          .from(users)
          .innerJoin(userStats, eq(users.id, userStats.userId))
          .where(and(gt(users.points, me.points), isNotNull(userStats.totalWorkouts)))
          .orderBy(users.points)
          .limit(1);
        if (next && rank - 1 > leaderboard.length) {
          leaderboard.push({
            rank: rank - 1, userId: next.id, name: next.name || 'Anonymous', points: next.points || 0,
            level: getLevel(next.points || 0), totalWorkouts: next.totalWorkouts || 0, isCurrentUser: false,
          });
        }
        leaderboard.push({
          rank, userId, name: me.name || 'Anonymous', points: me.points || 0,
          level: getLevel(me.points || 0), totalWorkouts: me.totalWorkouts || 0, isCurrentUser: true,
        });
      }
    }

    /*
     * The last seven days for everyone listed: when each person trained (the
     * phone buckets these into its own days) and the XP it earned, so the crew
     * can be ranked on this week as well as on all-time totals.
     */
    const since = new Date(Date.now() - 7 * 24 * 60 * 60 * 1000);
    const ids = leaderboard.map(u => u.userId);
    const recentRows = ids.length
      ? await db
          .select({ id: workoutSessions.id, userId: workoutSessions.userId, completedAt: workoutSessions.completedAt, xp: workoutSessions.xpAwarded })
          .from(workoutSessions)
          .where(and(inArray(workoutSessions.userId, ids), gte(workoutSessions.completedAt, since)))
      : [];
    const week = new Map<string, { xp: number; recent: string[] }>();
    // Each person's newest workout this week: the one Crew lets others cheer.
    const latest = new Map<string, { id: string; at: Date }>();
    for (const row of recentRows) {
      if (!row.completedAt) continue;
      const entry = week.get(row.userId) ?? { xp: 0, recent: [] };
      entry.xp += row.xp ?? 0;
      entry.recent.push(row.completedAt.toISOString());
      week.set(row.userId, entry);
      const newest = latest.get(row.userId);
      if (!newest || row.completedAt > newest.at) latest.set(row.userId, { id: row.id, at: row.completedAt });
    }
    const [cheers, faces] = await Promise.all([
      reactionsFor([...latest.values()].map(l => l.id)),
      ids.length
        ? db
            .select({ id: users.id, image: users.image, avatarUpdatedAt: users.avatarUpdatedAt })
            .from(users)
            .where(inArray(users.id, ids))
        : [],
    ]);
    const pictures = new Map(faces.map(f => [
      f.id,
      f.avatarUpdatedAt
        ? `/api/crew/${encodeURIComponent(f.id)}/avatar?v=${f.avatarUpdatedAt.getTime()}`
        : f.image,
    ]));
    const withWeek = leaderboard.map(u => {
      const w = week.get(u.userId);
      const l = latest.get(u.userId);
      return { ...u, avatarUrl: pictures.get(u.userId) ?? null,
        latest: l ? { sessionId: l.id, at: l.at.toISOString(), reactions: cheers.get(l.id) ?? [] } : null,
        weekXp: w?.xp ?? 0, weekWorkouts: w?.recent.length ?? 0, recent: (w?.recent ?? []).sort() };
    });

    const currentUserRank = leaderboard.find(u => u.isCurrentUser)?.rank ?? null;

    return successResponse({ leaderboard: withWeek, currentUserRank });
  } catch (error) {
    console.error('Leaderboard API error:', error);
    return errorResponse('Internal Server Error', 500);
  }
}
