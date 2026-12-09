import { z } from 'zod';

/**
 * What a linked Health workout measured beyond heart rate and calories, for
 * cardio: the session page shows pace, climb and cadence from it. Every
 * field is optional; the Watch measures what the activity allows.
 */
export const healthMetricsSchema = z.object({
  /** What the Watch recorded it as, e.g. "outdoorRun". */
  activity: z.string().max(40).optional(),
  /** Metres. */
  distance: z.number().nonnegative().max(1_000_000).nullable().optional(),
  /** Metres climbed. */
  elevationGain: z.number().nonnegative().max(20_000).nullable().optional(),
  /** Steps or revolutions a minute. */
  avgCadence: z.number().nonnegative().max(400).nullable().optional(),
  /** Watts. */
  avgPower: z.number().nonnegative().max(3000).nullable().optional(),
  /** Metres a second, moving. */
  avgSpeed: z.number().nonnegative().max(100).nullable().optional(),
  hasRoute: z.boolean().optional(),
});

export type HealthMetrics = z.infer<typeof healthMetricsSchema>;

/** Null when there's nothing worth keeping, so a strength link stores none. */
export function cleanHealthMetrics(m: HealthMetrics | null | undefined): HealthMetrics | null {
  if (!m) return null;
  const out: HealthMetrics = {};
  for (const [k, v] of Object.entries(m) as [keyof HealthMetrics, unknown][]) {
    if (v !== null && v !== undefined && v !== false) (out as Record<string, unknown>)[k] = v;
  }
  const measured = Object.keys(out).some(k => k !== 'activity');
  return measured ? out : null;
}
