import { describe, expect, it } from 'bun:test';
import { setEntryRows } from '@/lib/workout/setEntries';
import type { ExercisePerformance } from '@/types/workout';

const at = new Date('2026-11-02T18:00:00Z');
const set = (reps: number, weight: number, extra: object = {}) =>
  ({ setId: 's', actualReps: reps, actualWeight: weight, completed: true, skipped: false, ...extra });

describe('set_entries rows', () => {
  const performance = {
    'exercise-2': { exerciseKey: 'Dumbbell Bench Press', perSide: true, sets: [set(10, 30)], totalVolume: 600 },
    'exercise-1': {
      exerciseKey: 'squat', totalVolume: 1000,
      sets: [set(5, 100), set(5, 100, { skipped: true }), set(5, 100, { completed: false }), set(5, 100)],
    },
  } as unknown as Record<string, ExercisePerformance>;
  const template = { exercises: [{ id: 'exercise-1' }, { id: 'exercise-2' }] } as never;

  const rows = setEntryRows({ sessionId: 'sess', userId: 'u', performedAt: at, performance, template });

  it('keeps only completed, unskipped sets', () => {
    expect(rows.filter(r => r.exerciseIndex === 0)).toHaveLength(2);
  });

  it('orders exercises by the template, and numbers sets from zero', () => {
    expect(rows.map(r => [r.exerciseIndex, r.setIndex])).toEqual([[0, 0], [0, 1], [1, 0]]);
  });

  it('counts per-side volume the way the session did', () => {
    const dumbbell = rows.find(r => r.exerciseIndex === 1)!;
    expect(dumbbell.perSide).toBe(true);
    expect(dumbbell.volume).toBe(600);
  });

  it('stores canonical exercise keys', () => {
    expect(new Set(rows.map(r => r.exerciseKey)).size).toBe(2);
    expect(rows.every(r => r.exerciseKey === r.exerciseKey.trim())).toBe(true);
  });

  it('has nothing for a session without performance', () => {
    expect(setEntryRows({ sessionId: 's', userId: 'u', performedAt: at, performance: null })).toEqual([]);
  });

  it('drops values that are not finite numbers', () => {
    const odd = { e: { exerciseKey: 'squat', sets: [set(5, NaN, { actualRpe: 'hard' })], totalVolume: 0 } } as never;
    const [row] = setEntryRows({ sessionId: 's', userId: 'u', performedAt: at, performance: odd });
    expect(row.weight).toBeNull();
    expect(row.rpe).toBeNull();
  });
});
