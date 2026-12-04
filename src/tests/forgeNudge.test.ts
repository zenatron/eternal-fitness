import { describe, expect, it } from 'bun:test';
import { forgeNudgeFor, WINDOW_HOURS } from '@/lib/workout/forgeNudge';
import { computeStreakFromDates } from '@/lib/workout/completion';

const NY = 'America/New_York';
const H = 3_600_000;
// Workouts every other day for a week, the last at 6pm New York on 2026-08-10 (22:00 UTC).
const last = new Date(Date.UTC(2026, 7, 10, 22));
const history = [3, 2, 1, 0].map(i => new Date(last.getTime() - i * 48 * H));
const coolsAt = computeStreakFromDates(history, NY, 0, last).coolsAt!;

const at = (hoursBeforeCooling: number) => new Date(coolsAt.getTime() - hoursBeforeCooling * H);
const decide = (now: Date, alreadyNudgedFor: Date | null = null) =>
  forgeNudgeFor({ completions: history, timeZone: NY, now, alreadyNudgedFor });

describe('forge nudge', () => {
  it('stays quiet while the forge has hours to spare', () => {
    expect(decide(at(WINDOW_HOURS + 1))).toBeNull();
  });

  it('warns inside the window, in waking hours, with the days and hours', () => {
    // Search the window for a daytime moment in New York.
    const moment = [5, 4, 3, 2, 1].map(at).find(d => {
      const h = Number(new Intl.DateTimeFormat('en-US', { timeZone: NY, hour: 'numeric', hourCycle: 'h23' }).format(d));
      return h >= 7 && h < 22;
    });
    expect(moment).toBeDefined();
    const decision = decide(moment!);
    expect(decision).not.toBeNull();
    expect(decision!.payload.body).toMatch(/^Lit \d+ days\. It goes out in about \d hours? unless you train\.$/);
    expect(decision!.coolsAt.getTime()).toBe(coolsAt.getTime());
  });

  it('never at night where the person is', () => {
    for (let h = 0.5; h <= WINDOW_HOURS; h += 0.5) {
      const now = at(h);
      const hour = Number(new Intl.DateTimeFormat('en-US', { timeZone: NY, hour: 'numeric', hourCycle: 'h23' }).format(now));
      if (hour >= 22 || hour < 7) expect(decide(now)).toBeNull();
    }
  });

  it('once per cooling', () => {
    const moment = [5, 4, 3, 2, 1].map(at).find(d => decide(d) !== null)!;
    expect(decide(moment, coolsAt)).toBeNull();
    expect(decide(moment, new Date(coolsAt.getTime() - 48 * H))).not.toBeNull();
  });

  it('says nothing once it has gone out', () => {
    expect(decide(new Date(coolsAt.getTime() + H))).toBeNull();
  });
});
