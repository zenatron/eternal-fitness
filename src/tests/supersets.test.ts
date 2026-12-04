import { describe, expect, test } from 'bun:test';
import { supersetsFrom } from '@/utils/workoutJsonUtils';

const built = (n: number) => Array.from({ length: n }, (_, i) => ({ id: `exercise-${i + 1}` }));

describe('supersetsFrom', () => {
  test('adjacent exercises sharing a group form one superset', () => {
    const out = supersetsFrom([{ supersetGroup: 'a' }, { supersetGroup: 'a' }, {}], built(3));
    expect(out.map((s) => s.exercises)).toEqual([['exercise-1', 'exercise-2']]);
  });

  test('a lone member is not a superset', () => {
    expect(supersetsFrom([{ supersetGroup: 'a' }, {}, { supersetGroup: 'b' }], built(3))).toEqual([]);
  });

  test('an id reused further down starts a separate superset', () => {
    const out = supersetsFrom(
      [{ supersetGroup: 'a' }, { supersetGroup: 'a' }, {}, { supersetGroup: 'a' }, { supersetGroup: 'a' }],
      built(5),
    );
    expect(out.map((s) => s.exercises)).toEqual([['exercise-1', 'exercise-2'], ['exercise-4', 'exercise-5']]);
    expect(new Set(out.map((s) => s.id)).size).toBe(2);
  });

  test('neighbouring groups stay apart', () => {
    const out = supersetsFrom(
      [{ supersetGroup: 'a' }, { supersetGroup: 'a' }, { supersetGroup: 'b' }, { supersetGroup: 'b' }, { supersetGroup: 'b' }],
      built(5),
    );
    expect(out.map((s) => s.exercises.length)).toEqual([2, 3]);
  });
});
