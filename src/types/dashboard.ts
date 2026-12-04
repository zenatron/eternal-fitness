import { WorkoutSession } from './workout';

// Activity data for workout calendar
export interface ActivityDay {
  date: string;
  completed: boolean;
}

// Recent activity entry
export interface ActivityEntry {
  id: number;
  title: string;
  /** ISO timestamp. Formatted client-side — see utils/relativeTime.ts. */
  completedAt: string | null;
  /** Pre-formatted because the unit depends on the user's profile, not the clock. Null when no weight was moved. */
  volumeLabel: string | null;
  /** The same volume as a number, in the user's unit. Null when no weight was moved. */
  volume: number | null;
  /** Active kcal from a linked Apple Health workout. Null when none is linked. */
  activeCalories?: number | null;
}
// Progress data
export interface ProgressData {
  workoutsCompleted: number;
  personalRecords: number;
  weightProgress: {
    current: number;
    goal: number;
    unit: string;
    /** Baseline the goal is measured from; null until a goal has been set. */
    startingWeight: number | null;
    /** Null when there is no baseline, so the UI can say so rather than show 0%. */
    percentage: number | null;
    /** Absolute amount left to go, in `unit`. */
    remaining: number;
    direction: 'lose' | 'gain' | 'maintain';
    reached: boolean;
  };
}

// Stats data
export interface StatsData {
  totalWorkouts: number;
  hoursTrained: number;
  totalExercises: number;
  activeWeeks: number;
  totalVolume: {
    amount: number;
    unit: string;
    percentIncrease: number;
    displayPercentage: number;
  };
}

// Dashboard data
export interface DashboardData {
  activityData: ActivityDay[];
  streak: number;
  progress: ProgressData;
  recentActivity: ActivityEntry[];
  upcomingWorkouts: WorkoutSession[];
  stats: StatsData;
  totalPoints: number;
  level: number;
}
