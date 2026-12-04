import { errorResponse, successResponse } from '@/lib/api/response';
import { getUserId } from '@/lib/auth';
import { db } from '@/lib/db';
import { users, userStats } from '@/lib/db/schema';
import { and, eq, desc, gt, isNotNull, count } from 'drizzle-orm';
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

    const currentUserRank = leaderboard.find(u => u.isCurrentUser)?.rank ?? null;

    return successResponse({ leaderboard, currentUserRank });
  } catch (error) {
    console.error('Leaderboard API error:', error);
    return errorResponse('Internal Server Error', 500);
  }
}
