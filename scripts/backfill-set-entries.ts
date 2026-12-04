/**
 * Fills set_entries for every completed session saved before the table
 * existed. Safe to run more than once: each session's rows are rewritten.
 *
 *   DATABASE_URL=... bun run scripts/backfill-set-entries.ts
 *
 * With --if-empty it does nothing once the table has any rows; the container
 * entrypoint runs it that way on every start, so the first deploy after the
 * table was added fills it and later starts skip it.
 */
import { asc, gt, and, isNotNull } from 'drizzle-orm';
import { db } from '@/lib/db';
import { setEntries, workoutSessions } from '@/lib/db/schema';
import { syncSetEntries } from '@/lib/workout/setEntries';

if (process.argv.includes('--if-empty')) {
  const [any] = await db.select({ id: setEntries.id }).from(setEntries).limit(1);
  if (any) {
    console.log('set_entries already filled; skipping backfill.');
    process.exit(0);
  }
}

const BATCH = 200;
let after = '00000000-0000-0000-0000-000000000000';
let sessions = 0, sets = 0;

for (;;) {
  const page = await db
    .select({ id: workoutSessions.id })
    .from(workoutSessions)
    .where(and(isNotNull(workoutSessions.completedAt), gt(workoutSessions.id, after)))
    .orderBy(asc(workoutSessions.id))
    .limit(BATCH);
  if (page.length === 0) break;
  for (const { id } of page) {
    sets += await db.transaction(tx => syncSetEntries(tx, id));
    sessions++;
  }
  after = page[page.length - 1].id;
  console.log(`${sessions} sessions, ${sets} sets`);
}

console.log(`Done: ${sessions} sessions, ${sets} sets.`);
process.exit(0);
