import { getUserId } from '@/lib/auth';
import { exercises } from '@/lib/exercises';
import { regionsForMuscle, BODY_REGIONS, type BodyRegion } from '@/lib/muscleRegions';
import { positionWeight } from '@/utils/muscleLoad';
import { defaultBarForExercise, isBarbellExercise } from '@/lib/exerciseLookup';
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
  name: string;
  muscles: string[];
  equipment: string[];
  perSide: boolean;
  exerciseType: 'strength' | 'cardio' | 'flexibility';
  barbell: boolean;
  defaultBar: string;
  regions: Partial<Record<BodyRegion, number>>;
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
      name: ex.name,
      muscles: ex.muscles,
      equipment: ex.equipment,
      perSide: ex.perSide ?? false,
      exerciseType: ex.exerciseType ?? 'strength',
      barbell: isBarbellExercise(key),
      defaultBar: defaultBarForExercise(key),
      regions: perSetRegions(ex.muscles),
    }));

    return successResponse({ exercises: list });
  } catch {
    return errorResponse('Failed to load the exercise library', 500);
  }
}
