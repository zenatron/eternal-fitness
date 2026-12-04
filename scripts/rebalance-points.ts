/**
 * One-off: move everyone's XP onto the rebalanced economy.
 *
 *   bun run scripts/rebalance-points.ts           # dry run: prints old → new
 *   bun run scripts/rebalance-points.ts --apply   # writes it
 *
 * What changed: achievements now pay a tenth of what they did, and each
 * workout now also pays 10 XP per completed set (up to 25). Rather than
 * rebuild totals from scratch — the per-workout record bonuses can't be
 * recovered, because superseded records aren't kept — it adjusts each
 * balance by exactly the two differences, which leaves record bonuses and
 * anything else already in the balance untouched:
 *
 *   new = old − 0.9 × (achievement XP at the old rates)
 *             + 10 × Σ min(completed sets, 25) over every logged session
 *
 * Run exactly once, after deploying the release that changes the rates:
 * running it twice takes the achievement difference twice. Do the dry run
 * first and keep its output; it is the record of everyone's old balance.
 */
import postgres from 'postgres';
import { drizzle } from 'drizzle-orm/postgres-js';
import { eq, sql } from 'drizzle-orm';
import { users, userStats, workoutSessions } from '../src/lib/db/schema';
import { ACHIEVEMENT_DEFINITIONS, TIER_POINTS } from '../src/types/achievements';
import { MAX_XP_SETS, XP_PER_SET } from '../src/lib/xp';
import { getLevel, getLevelTitle } from '../src/utils/levels';

const OLD_RATE = 10; // achievements paid ten times today's TIER_POINTS

async function main() {
  const apply = process.argv.includes('--apply');
  const client = postgres(process.env.DATABASE_URL!, { max: 1 });
  const db = drizzle(client);

  const rows = await db
    .select({ id: users.id, name: users.name, points: users.points, achievements: userStats.achievements })
    .from(users)
    .leftJoin(userStats, eq(users.id, userStats.userId));

  const setXP = await db
    .select({
      userId: workoutSessions.userId,
      xp: sql<number>`coalesce(sum(least(coalesce(${workoutSessions.totalSets}, 0), ${MAX_XP_SETS})), 0)::int * ${XP_PER_SET}`,
    })
    .from(workoutSessions)
    .where(sql`${workoutSessions.completedAt} is not null`)
    .groupBy(workoutSessions.userId);
  const bySession = new Map(setXP.map((r) => [r.userId, r]));

  console.log(apply ? 'Applying.' : 'Dry run — pass --apply to write.');
  for (const u of rows) {
    const unlocked: string[] = (u.achievements as any)?.unlockedAchievements ?? [];
    const achievementNow = unlocked.reduce((t, id) => {
      const def = ACHIEVEMENT_DEFINITIONS.find((d) => d.id === id);
      return t + (TIER_POINTS[def?.tier as keyof typeof TIER_POINTS] ?? def?.points ?? 0);
    }, 0);
    const s = bySession.get(u.id);
    const next = Math.max(0, Math.round(u.points - achievementNow * (OLD_RATE - 1) + (s?.xp ?? 0)));

    const label = `${u.name ?? u.id}: ${u.points} (L${getLevel(u.points)}) → ${next} (L${getLevel(next)} ${getLevelTitle(getLevel(next))})`;
    console.log(label);
    if (apply) await db.update(users).set({ points: next }).where(eq(users.id, u.id));
  }

  await client.end();
}

main().catch((err) => {
  console.error('Rebalance failed:', err);
  process.exit(1);
});
