import { eq } from 'drizzle-orm';
import { db } from '@/lib/db';
import { userExercises } from '@/lib/db/schema';
import { resolveExercise } from '@/lib/exerciseLookup';
import type { DbClient } from '@/lib/achievements';
import type { FormExercise } from '@/types/workout';

/** What an exercise trains and needs, by the key a workout stored. */
export type ExerciseLookup = (key: string | undefined | null) => FormExercise | undefined;

/**
 * The library plus the exercises this person added. `resolveExercise` alone
 * knows only the library, so a custom lift trained nothing as far as recovery
 * and the muscle charts could tell.
 */
export async function exerciseLookupFor(userId: string, client: DbClient = db): Promise<ExerciseLookup> {
  const rows = await client.select().from(userExercises).where(eq(userExercises.userId, userId));
  if (rows.length === 0) return resolveExercise;
  const normalise = (key: string) => key.toLowerCase().replace(/[^\p{L}\p{N}]/gu, '');
  const custom = new Map(
    rows.map((r) => [
      normalise(r.name),
      {
        name: r.name,
        muscles: r.muscles,
        equipment: r.equipment,
        perSide: r.perSide,
        exerciseType: r.exerciseType as FormExercise['exerciseType'],
      } satisfies FormExercise,
    ]),
  );
  return (key) => resolveExercise(key) ?? (key ? custom.get(normalise(key)) : undefined);
}
