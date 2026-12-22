import { formatVolume } from '@/utils/formatters';
import { errorResponse, successResponse } from '@/lib/api/response';
import { getUserId } from '@/lib/auth';
import { db } from '@/lib/db';
import { users, userStats, monthlyStats, workoutSessions } from '@/lib/db/schema';
import { eq, and, isNotNull, isNull, gte, desc, asc, or } from 'drizzle-orm';
import { addDays, dayKeyOf, monthOf, resolveTimeZone, startOfDayInZone, todayKey } from '@/utils/datetime';
import { computeStreakFromDates } from '@/lib/workout/completion';
import { getLevel } from '@/utils/levels';
import { calculateWeightGoalProgress } from '@/utils/weightGoal';
import { sessionDisplayName, snapshotNameSql } from '@/lib/sessionName';

/** The dashboard card only ever renders a few of these. */
const UPCOMING_WORKOUTS_LIMIT = 10;

export async function GET() {
  try {
    const userId = await getUserId();
    if (!userId) return errorResponse('Unauthorized', 401);

    // Explicit projections: `select()` with no columns pulled whole rows on
    // every dashboard load, including the dashboardConfig, achievements and
    // active-workout JSONB blobs that this endpoint never looks at.
    const [user] = await db
      .select({
        points: users.points,
        weight: users.weight,
        weightGoal: users.weightGoal,
        startingWeight: users.startingWeight,
        useMetric: users.useMetric,
        timeZone: users.timeZone,
      })
      .from(users)
      .where(eq(users.id, userId));
    if (!user) return errorResponse('User not found', 404);

    // Every "which day?" below is answered in this zone. Falls back to UTC,
    // which is what this route silently assumed for every user before.
    const timeZone = resolveTimeZone(user.timeZone);

    const { year: currentYear, month: currentMonth } = monthOf(todayKey(timeZone));
    const prevMonth = currentMonth === 1 ? 12 : currentMonth - 1;
    const prevYear = currentMonth === 1 ? currentYear - 1 : currentYear;

    // The first instant of the earliest day the grid shows, in the user's zone —
    // not 30×24h before now, which clips part of the oldest day when the user is
    // ahead of UTC.
    const thirtyDaysAgo = startOfDayInZone(addDays(todayKey(timeZone), -29), timeZone);

    /*
     * The five data sources are independent of each other once the timezone is
     * known, so they run as one parallel batch — each used to be awaited in
     * sequence, five round trips on the app's heaviest endpoint.
     */
    const [statsRows, monthly, recentSessions, sessionsLast30Days, upcomingWorkouts, allCompletions] = await Promise.all([
      db
        .select({
          totalWorkouts: userStats.totalWorkouts,
          totalExercises: userStats.totalExercises,
          totalVolume: userStats.totalVolume,
          totalTrainingHours: userStats.totalTrainingHours,
          longestStreak: userStats.longestStreak,
          activeWeeks: userStats.activeWeeks,
          personalRecords: userStats.personalRecords,
        })
        .from(userStats)
        .where(eq(userStats.userId, userId)),

      /*
       * Must agree with how `recordWorkoutCompletion` files a workout, which is by
       * the user's calendar month. Reading "now" in the server's zone instead meant
       * that on the last day of a month the dashboard could query the *next*
       * month's row — empty — and report zero progress to a user who had trained
       * that morning.
       */
      db
        .select()
        .from(monthlyStats)
        .where(and(
          eq(monthlyStats.userId, userId),
          or(
            and(eq(monthlyStats.year, currentYear), eq(monthlyStats.month, currentMonth)),
            and(eq(monthlyStats.year, prevYear), eq(monthlyStats.month, prevMonth)),
          ),
        )),

      db.query.workoutSessions.findMany({
        where: and(eq(workoutSessions.userId, userId), isNotNull(workoutSessions.completedAt)),
        orderBy: desc(workoutSessions.completedAt),
        limit: 3,
        // Only the four fields rendered by RecentActivityCard — the relational
        // query default pulls every column, including the multi-hundred-KB
        // performanceData blob, three times per dashboard load.
        columns: {
          id: true,
          completedAt: true,
          totalVolume: true,
          activeCalories: true,
        },
        extras: { snapshotName: snapshotNameSql.as('snapshot_name') },
        with: { workoutTemplate: { columns: { id: true, name: true } } },
      }),

      db
        .select({ completedAt: workoutSessions.completedAt })
        .from(workoutSessions)
        .where(and(
          eq(workoutSessions.userId, userId),
          gte(workoutSessions.completedAt, thirtyDaysAgo),
          isNotNull(workoutSessions.completedAt),
        ))
        .orderBy(asc(workoutSessions.completedAt)),

      // The dashboard card shows a handful of upcoming sessions, but this fetched
      // every incomplete row a user had ever created — including long-abandoned
      // scheduled workouts from years back — and pulled the full session row with
      // its JSONB for each one.
      db.query.workoutSessions.findMany({
        // From the start of today: ordered ascending, a long-abandoned plan from
        // last year sorted to the top and pushed this week's off the card.
        // Overdue ones stay listed on the Workouts page.
        where: and(
          eq(workoutSessions.userId, userId),
          isNull(workoutSessions.completedAt),
          gte(workoutSessions.scheduledAt, startOfDayInZone(todayKey(timeZone), timeZone)),
        ),
        orderBy: asc(workoutSessions.scheduledAt),
        columns: {
          id: true,
          scheduledAt: true,
          notes: true,
          workoutTemplateId: true,
        },
        with: { workoutTemplate: { columns: { id: true, name: true } } },
        limit: UPCOMING_WORKOUTS_LIMIT,
      }),

      // The forge is computed live: the stored currentStreak is only written
      // at completion, so it never cooled on its own and read "12" to someone
      // who had stopped training a fortnight ago. One timestamp column per
      // workout is cheap even for years of history.
      db
        .select({ completedAt: workoutSessions.completedAt })
        .from(workoutSessions)
        .where(and(eq(workoutSessions.userId, userId), isNotNull(workoutSessions.completedAt))),
    ]);

    const stats = statsRows[0];

    const currentMonthStats = monthly.find(s => s.year === currentYear && s.month === currentMonth) || null;
    const prevMonthStats = monthly.find(s => s.year === prevYear && s.month === prevMonth) || null;

    const volumeChange = prevMonthStats && prevMonthStats.volume > 0
      ? Math.round(((currentMonthStats?.volume || 0) - prevMonthStats.volume) / prevMonthStats.volume * 100)
      : (currentMonthStats?.volume || 0) > 0 ? 100 : 0;

    /*
     * The grid used to build its 30 cells with `date.setDate(...)` — server-local
     * days — while labelling them with the *UTC* components of that date. The two
     * disagree for most of the day outside UTC, so a workout could light up the
     * neighbouring cell, or none at all.
     */
    const completedDays = new Set(
      sessionsLast30Days.map(s => dayKeyOf(s.completedAt!, timeZone)),
    );

    const today = todayKey(timeZone);
    const activityData = [];
    for (let i = 29; i >= 0; i--) {
      const day = addDays(today, -i);
      activityData.push({ date: day, completed: completedDays.has(day) });
    }

    const forge = computeStreakFromDates(
      allCompletions.map(s => s.completedAt!),
      timeZone,
      stats?.longestStreak ?? 0,
    );

    let personalRecordsCount = 0;
    if (stats?.personalRecords) {
      const personalRecords = stats.personalRecords as any;
      personalRecordsCount = Object.keys(personalRecords).reduce((count, exerciseName) => {
        const exercisePR = personalRecords[exerciseName];
        let exerciseCount = 0;
        if (exercisePR.maxWeight) exerciseCount++;
        if (exercisePR.maxVolume) exerciseCount++;
        if (exercisePR.maxDuration) exerciseCount++;
        if (exercisePR.maxDistance) exerciseCount++;
        return count + exerciseCount;
      }, 0);
    }

    const dashboardData = {
      activityData,
      // Days the forge has stayed lit, rest days included.
      streak: forge.currentStreak,
      longestStreak: forge.longestStreak,
      // 0…1, and when it will drop below lit if nothing stokes it.
      forgeHeat: Math.round(forge.heat * 1000) / 1000,
      forgeCoolsAt: forge.coolsAt?.toISOString() ?? null,
      progress: {
        workoutsCompleted: stats?.totalWorkouts || 0,
        /** Finished this calendar month, in the user's zone. */
        workoutsThisMonth: currentMonthStats?.workoutsCount ?? 0,
        personalRecords: personalRecordsCount,
        weightProgress: (() => {
          // Direction-aware, measured from the weight recorded when the goal was
          // set. See utils/weightGoal.ts for why the old current/goal ratio was
          // wrong for anyone trying to lose weight.
          const progress = calculateWeightGoalProgress(
            user.weight,
            user.weightGoal,
            user.startingWeight
          );

          return {
            current: user.weight || 0,
            goal: user.weightGoal || 0,
            startingWeight: progress?.startingWeight ?? null,
            unit: user.useMetric ? 'kg' : 'lbs',
            percentage: progress?.percentage ?? 0,
            remaining: progress?.remaining ?? 0,
            direction: progress?.direction ?? 'maintain',
            reached: progress?.reached ?? false,
          };
        })(),
      },
      recentActivity: recentSessions.map(session => {
        // Same formatter as every other volume figure, so this one stops being
        // the lone capital "K".
        const formattedVolume = formatVolume(session.totalVolume, user.useMetric);

        return {
          id: session.id,
          title: sessionDisplayName(session),
          // The raw timestamp, not a rendered "2m ago". This response is cached
          // by React Query for five minutes and persisted to IndexedDB, so any
          // relative string baked in here is stale the moment it is stored — the
          // client formats it at render time instead. See utils/relativeTime.ts.
          completedAt: session.completedAt?.toISOString() ?? null,
          // Null for sessions that moved no weight (a run), rather than "0 lbs".
          volumeLabel: session.totalVolume > 0 ? formattedVolume : null,
          // The figure itself, for clients that format numbers their own way
          // (the iOS app shortens only past 10,000, like its other figures).
          volume: session.totalVolume > 0 ? session.totalVolume : null,
          // From a linked Watch workout; null when none is linked.
          activeCalories: session.activeCalories != null ? Math.round(session.activeCalories) : null,
        };
      }),
      stats: {
        totalWorkouts: stats?.totalWorkouts || 0,
        hoursTrained: stats?.totalTrainingHours || 0,
        totalExercises: stats?.totalExercises || 0,
        activeWeeks: stats?.activeWeeks || 0,
        totalVolume: {
          amount: stats?.totalVolume || 0,
          unit: user.useMetric ? 'kg' : 'lbs',
          percentIncrease: volumeChange,
        },
      },
      upcomingWorkouts,
      totalPoints: user.points || 0,
      level: getLevel(user.points || 0),
    };

    return successResponse(dashboardData);
  } catch (error) {
    console.error('Dashboard API error:', error);
    return errorResponse('Internal Server Error', 500);
  }
}
