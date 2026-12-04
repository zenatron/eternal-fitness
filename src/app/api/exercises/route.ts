import { NextRequest } from 'next/server';
import { eq } from 'drizzle-orm';
import { z } from 'zod';
import { getUserId } from '@/lib/auth';
import { db } from '@/lib/db';
import { userExercises } from '@/lib/db/schema';
import { exercises } from '@/lib/exercises';
import { regionsForMuscle, BODY_REGIONS, type BodyRegion } from '@/lib/muscleRegions';
import { positionWeight } from '@/utils/muscleLoad';
import { defaultBarForExercise, exerciseSlug, isBarbellExercise, resolveExercise } from '@/lib/exerciseLookup';
import { errorResponse, successResponse } from '@/lib/api/response';

/**
 * The exercise library, for native clients.
 *
 * The web bundles `lib/exercises.ts` directly; the iOS app fetches it here so
 * the two never drift. `regions` is the per-set region load an exercise puts
 * on the body (the same weighting `computeRegionLoad` uses for one completed
 * set at reference effort), so a client can rank templates against recovery
 * without re-implementing the muscle-to-region mapping.
 */
export interface LibraryExerciseDTO {
  key: string;
  /** Stable id; see exerciseSlug. */
  slug: string;
  name: string;
  muscles: string[];
  equipment: string[];
  perSide: boolean;
  exerciseType: 'strength' | 'cardio' | 'flexibility';
  barbell: boolean;
  defaultBar: string;
  regions: Partial<Record<BodyRegion, number>>;
  /** Set for exercises the person added; its row id, for deleting. */
  customId?: string;
}

function perSetRegions(muscles: string[]): Partial<Record<BodyRegion, number>> {
  const load: Partial<Record<BodyRegion, number>> = {};
  muscles.forEach((muscle, index) => {
    const share = positionWeight(index);
    for (const [region, weight] of Object.entries(regionsForMuscle(muscle))) {
      const r = region as BodyRegion;
      load[r] = (load[r] ?? 0) + share * (weight ?? 0);
    }
  });
  // Stable key order and no zero entries keep the payload small.
  return Object.fromEntries(
    BODY_REGIONS.filter((r) => (load[r] ?? 0) > 0).map((r) => [r, Math.round(load[r]! * 1000) / 1000])
  );
}

export async function GET() {
  try {
    const userId = await getUserId();
    if (!userId) return errorResponse('Unauthorized', 401);

    const list: LibraryExerciseDTO[] = Object.entries(exercises).map(([key, ex]) => ({
      key,
      slug: exerciseSlug(ex.name),
      name: ex.name,
      muscles: ex.muscles,
      equipment: ex.equipment,
      perSide: ex.perSide ?? false,
      exerciseType: ex.exerciseType ?? 'strength',
      barbell: isBarbellExercise(key),
      defaultBar: defaultBarForExercise(key),
      regions: perSetRegions(ex.muscles),
    }));

    const custom = await db.select().from(userExercises).where(eq(userExercises.userId, userId));
    for (const ex of custom) list.push(customDTO(ex));

    return successResponse({ exercises: list });
  } catch {
    return errorResponse('Failed to load the exercise library', 500);
  }
}

function customDTO(ex: typeof userExercises.$inferSelect): LibraryExerciseDTO {
  return {
    // Keyed by name, like the library, which is what workouts store.
    key: ex.name,
    slug: ex.slug,
    name: ex.name,
    muscles: ex.muscles,
    equipment: ex.equipment,
    perSide: ex.perSide,
    exerciseType: ex.exerciseType as LibraryExerciseDTO['exerciseType'],
    barbell: ex.equipment.some((e) => /barbell|smith|trap bar|ez-curl/i.test(e)),
    defaultBar: 'olympic',
    regions: perSetRegions(ex.muscles),
    customId: ex.id,
  };
}

const createSchema = z.object({
  name: z.string().trim().min(2).max(80),
  muscles: z.array(z.string().trim().min(1).max(40)).max(8).default([]),
  equipment: z.array(z.string().trim().min(1).max(40)).max(4).default([]),
  exerciseType: z.enum(['strength', 'cardio', 'flexibility']).default('strength'),
  perSide: z.boolean().default(false),
});

/** Adds a custom exercise to the person's library. */
export async function POST(request: NextRequest) {
  try {
    const userId = await getUserId();
    if (!userId) return errorResponse('Unauthorized', 401);

    const parsed = createSchema.safeParse(await request.json().catch(() => null));
    if (!parsed.success) return errorResponse('Invalid exercise', 400, parsed.error.errors);
    const input = parsed.data;

    const slug = exerciseSlug(input.name);
    if (!slug) return errorResponse('The name needs at least one letter or number', 400);
    // The library already has it, under some spelling: point there instead.
    const existing = resolveExercise(input.name);
    if (existing) return errorResponse(`${existing.name} is already in the library`, 409, { name: existing.name });

    const [row] = await db
      .insert(userExercises)
      .values({ userId, slug, ...input })
      .onConflictDoNothing({ target: [userExercises.userId, userExercises.slug] })
      .returning();
    if (!row) return errorResponse(`You already have an exercise called ${input.name}`, 409);

    return successResponse({ exercise: customDTO(row) }, 201);
  } catch (error) {
    console.error('Failed to add exercise:', error);
    return errorResponse('Failed to add the exercise', 500);
  }
}
