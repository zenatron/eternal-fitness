import { describe, expect, test } from 'bun:test';
import { convertMass, convertRecords, convertWorkoutJson } from '@/lib/workout/convertUnits';

describe('unit conversion', () => {
  test('there and back changes nothing, for every plate-loadable weight', () => {
    for (let w = 0; w <= 1000; w += 0.25) {
      expect(convertMass(convertMass(w, true), false)).toBe(w);
      expect(convertMass(convertMass(w, false), true)).toBe(w);
    }
  });

  test('converts weights and volumes, and nothing else', () => {
    const at = new Date();
    const json = {
      startedAt: at,
      performance: {
        a: {
          exerciseKey: 'Bench Press',
          totalVolume: 675,
          sets: [{ setId: 's', actualWeight: 135, actualReps: 5, actualDistance: 1000, actualDuration: 60 }],
        },
      },
      metrics: {
        totalSets: 1,
        personalRecords: [
          { exerciseKey: 'Bench Press', type: 'weight', value: 135, improvement: 5 },
          { exerciseKey: 'Run', type: 'distance', value: 1000, improvement: 5 },
        ],
      },
      exercises: [{ sets: [{ targetWeight: 0, targetReps: 5 }, { targetReps: 5 }] }],
    };
    const kg = convertWorkoutJson(json, true);
    expect(kg.startedAt).toBe(at);
    expect(kg.performance.a.sets[0]).toMatchObject({ actualReps: 5, actualDistance: 1000, actualDuration: 60 });
    expect(kg.performance.a.sets[0].actualWeight).toBeCloseTo(61.235, 3);
    expect(kg.performance.a.totalVolume).toBeCloseTo(306.17, 2);
    expect(kg.metrics.personalRecords[0].value).toBeCloseTo(61.235, 3);
    expect(kg.metrics.personalRecords[1].value).toBe(1000);
    expect(kg.exercises[0].sets).toEqual([{ targetWeight: 0, targetReps: 5 }, { targetReps: 5 }]);
    expect(convertWorkoutJson(kg, false)).toEqual(json);
  });

  test('records convert loads but not durations', () => {
    const base = { achievedAt: 'x', sessionId: 's' };
    const kg = convertRecords(
      { Bench: { maxWeight: { value: 220.462262, reps: 1, ...base }, maxDuration: { value: 60, ...base } } }, true);
    expect(kg.Bench.maxWeight?.value).toBe(100);
    expect(kg.Bench.maxDuration?.value).toBe(60);
  });
});
