import { z } from 'zod';

/**
 * Gyms and favourite exercises, whole: the phone sends all of it each time.
 *
 * Unknown keys are dropped, which is how a gym's location stays on the phone
 * even if a client sent one.
 */
export const trainingSetupSchema = z.object({
  gyms: z
    .array(
      z.object({
        id: z.string().uuid(),
        name: z.string().trim().min(1).max(80),
        equipment: z.array(z.string().max(40)).max(40),
      }),
    )
    .max(50),
  favoriteExercises: z.array(z.string().min(1).max(200)).max(1000),
});

export type TrainingSetup = z.infer<typeof trainingSetupSchema>;
