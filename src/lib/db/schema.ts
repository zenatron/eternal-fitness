import {
  pgTable,
  uuid,
  text,
  timestamp,
  integer,
  doublePrecision,
  boolean,
  jsonb,
  index,
  primaryKey,
  unique,
  uniqueIndex,
} from 'drizzle-orm/pg-core';
import { relations, sql } from 'drizzle-orm';
import type { WorkoutTemplateData, WorkoutSessionData, ActiveWorkoutSessionData } from '@/types/workout';
import type { HealthMetrics } from '@/lib/workout/healthMetrics';
import type { UserPersonalRecords } from '@/types/personalRecords';
import type { UserAchievements } from '@/types/achievements';
import type { DashboardConfig } from '@/types/dashboard-config';
import type { TrainingSetup } from '@/lib/validation/trainingSetup';

export const users = pgTable(
  'users',
  {
    id: text('id').primaryKey(),
    email: text('email').notNull().unique(),
    name: text('name'),
    createdAt: timestamp('created_at', { withTimezone: true }).notNull().defaultNow(),
    updatedAt: timestamp('updated_at', { withTimezone: true }).notNull().defaultNow().$onUpdate(() => new Date()),
    age: integer('age'),
    gender: text('gender'),
    height: doublePrecision('height'),
    weight: doublePrecision('weight'),
    useMetric: boolean('use_metric').notNull().default(false),
    points: integer('points').notNull().default(0),
    dashboardConfig: jsonb('dashboard_config').$type<DashboardConfig>(),
    /**
     * Accent theme id (see types/theme.ts). Nullable rather than defaulted so
     * "never chose one" is distinguishable from "deliberately chose Forge" —
     * the provider needs that to decide whether to adopt this device's local
     * choice or the account's.
     */
    accentTheme: text('accent_theme'),
    weightGoal: doublePrecision('weight_goal'),
    /**
     * Picture URL from the OIDC `picture` claim, used when the user has not
     * uploaded their own. Refreshed on each sign-in.
     */
    image: text('image'),
    /**
     * Custom avatar, overriding `image`. Stored as bytes rather than on disk so
     * it survives container restarts, needs no extra volume, and is included in
     * an ordinary database dump. A 256px lossy WebP is ~10-20KB, so the row
     * stays small.
     */
    avatarData: text('avatar_data'),
    avatarUpdatedAt: timestamp('avatar_updated_at', { withTimezone: true }),
    /**
     * Weight recorded when the current goal was set — the baseline progress is
     * measured from. Without it, "progress toward goal" is not computable: a
     * bare current/goal ratio rises as a weight-loss user moves *away* from
     * target. Captured automatically when a goal is first set or changed.
     */
    startingWeight: doublePrecision('starting_weight'),
    /**
     * IANA timezone name (e.g. `America/New_York`), reported by the browser and
     * refreshed whenever it changes.
     *
     * Streaks, monthly totals and the activity grid are all "which calendar day
     * was this?" questions, and they are answered on the server — inside a
     * container that runs in UTC. Without this column the server had no choice
     * but to bucket by UTC, so an evening workout anywhere in the Americas
     * counted toward the *following* day, and one finished on the last evening
     * of a month landed in the next month's totals.
     *
     * Nullable because it can only be learned from a client: rows predating this
     * column, and any user who has not opened the app since, fall back to UTC —
     * exactly the behaviour they had before.
     */
    timeZone: text('time_zone'),
    /** Gyms and favourite exercises, so a new phone has them. Never where a gym is. */
    trainingSetup: jsonb('training_setup').$type<TrainingSetup>(),
  },
);

export const workoutTemplates = pgTable(
  'workout_templates',
  {
    id: text('id').primaryKey().$defaultFn(() => createId()),
    name: text('name').notNull(),
    description: text('description'),
    favorite: boolean('favorite').notNull().default(false),
    createdAt: timestamp('created_at', { withTimezone: true }).notNull().defaultNow(),
    updatedAt: timestamp('updated_at', { withTimezone: true }).notNull().defaultNow().$onUpdate(() => new Date()),
    workoutData: jsonb('workout_data').$type<WorkoutTemplateData>(),
    totalVolume: doublePrecision('total_volume').notNull().default(0),
    estimatedDuration: integer('estimated_duration').notNull().default(0),
    exerciseCount: integer('exercise_count').notNull().default(0),
    difficulty: text('difficulty').notNull().default('intermediate'),
    workoutType: text('workout_type').notNull().default('strength'),
    tags: text('tags').array().notNull().default([]),
    userId: text('user_id').notNull().references(() => users.id, { onDelete: 'cascade' }),
  },
  (table) => [
    index('workout_templates_user_id_idx').on(table.userId),
    index('workout_templates_workout_type_idx').on(table.workoutType),
    index('workout_templates_difficulty_idx').on(table.difficulty),
    index('workout_templates_favorite_idx').on(table.favorite),
  ],
);

export const workoutSessions = pgTable(
  'workout_sessions',
  {
    id: uuid('id').primaryKey().defaultRandom(),
    completedAt: timestamp('completed_at', { withTimezone: true }),
    scheduledAt: timestamp('scheduled_at', { withTimezone: true }),
    // NOTE: stored in SECONDS. Every writer must store seconds and every reader
    // must divide by 3600 for hours. See scripts/reset-training-hours.ts for the
    // historical units fix.
    duration: integer('duration'),
    notes: text('notes'),
    totalVolume: doublePrecision('total_volume').notNull().default(0),
    createdAt: timestamp('created_at', { withTimezone: true }).notNull().defaultNow(),
    updatedAt: timestamp('updated_at', { withTimezone: true }).notNull().defaultNow().$onUpdate(() => new Date()),
    performanceData: jsonb('performance_data').$type<WorkoutSessionData>(),
    totalSets: integer('total_sets').notNull().default(0),
    totalExercises: integer('total_exercises').notNull().default(0),
    personalRecords: jsonb('personal_records'),
    /** XP completing this session awarded; null for sessions from before it was stored. */
    xpAwarded: integer('xp_awarded'),
    /**
     * The Apple Health workout (usually from the Watch) this session is the
     * same training as: its HKWorkout UUID. Set by the phone when the two
     * overlap in time; one Health workout links to at most one session.
     */
    healthWorkoutId: text('health_workout_id'),
    /** The app or device that recorded it, e.g. "Apple Watch". */
    healthSource: text('health_source'),
    /** Active kilocalories the linked workout measured. */
    activeCalories: doublePrecision('active_calories'),
    avgHeartRate: doublePrecision('avg_heart_rate'),
    maxHeartRate: doublePrecision('max_heart_rate'),
    /**
     * The linked workout's cardio, when it was cardio: what it was recorded
     * as, distance (m), climb (m), average cadence, power (W) and speed (m/s),
     * and whether Health holds its route. The route itself stays in Health.
     */
    healthMetrics: jsonb('health_metrics').$type<HealthMetrics>(),
    userId: text('user_id').notNull().references(() => users.id, { onDelete: 'cascade' }),
    workoutTemplateId: text('workout_template_id').references(() => workoutTemplates.id),
  },
  (table) => [
    index('workout_sessions_user_id_idx').on(table.userId),
    index('workout_sessions_completed_at_idx').on(table.completedAt),
    index('workout_sessions_workout_template_id_idx').on(table.workoutTemplateId),
    // The hottest pattern in the app is "this user's completed sessions, newest
    // first" — streaks, dashboard, history lists, stats and achievements all
    // issue it. The single-column indexes above make Postgres pick one and sort
    // or heap-fetch the rest; the composite serves the whole shape.
    index('workout_sessions_user_completed_idx').on(table.userId, table.completedAt.desc()),
    // The dashboard "upcoming workouts" query: scheduled, not yet completed.
    // Partial keeps it tiny — completed rows are the vast majority.
    index('workout_sessions_user_scheduled_idx')
      .on(table.userId, table.scheduledAt)
      .where(sql`completed_at IS NULL`),
    uniqueIndex('workout_sessions_user_health_workout_idx')
      .on(table.userId, table.healthWorkoutId)
      .where(sql`health_workout_id IS NOT NULL`),
  ],
);

export const userStats = pgTable(
  'user_stats',
  {
    id: uuid('id').primaryKey().defaultRandom(),
    // Cascade, like every other per-user table: deleting a user used to fail
    // on these two foreign keys and leave the account half-removed.
    userId: text('user_id').notNull().unique().references(() => users.id, { onDelete: 'cascade' }),
    totalWorkouts: integer('total_workouts').notNull().default(0),
    totalSets: integer('total_sets').notNull().default(0),
    totalExercises: integer('total_exercises').notNull().default(0),
    totalVolume: doublePrecision('total_volume').notNull().default(0),
    totalTrainingHours: doublePrecision('total_training_hours').notNull().default(0),
    currentStreak: integer('current_streak').notNull().default(0),
    longestStreak: integer('longest_streak').notNull().default(0),
    lastWorkoutAt: timestamp('last_workout_at', { withTimezone: true }),
    /** The coolsAt the last forge nudge warned about, so each cooling is nudged once. */
    forgeNudgedFor: timestamp('forge_nudged_for', { withTimezone: true }),
    activeWeeks: integer('active_weeks').notNull().default(0),
    personalRecords: jsonb('personal_records').$type<UserPersonalRecords>(),
    achievements: jsonb('achievements').$type<UserAchievements>(),
    uniqueExercises: integer('unique_exercises').notNull().default(0),
    createdAt: timestamp('created_at', { withTimezone: true }).notNull().defaultNow(),
    updatedAt: timestamp('updated_at', { withTimezone: true }).notNull().defaultNow().$onUpdate(() => new Date()),
  },
);

/**
 * The workout in progress, one per user at most (the primary key enforces it).
 *
 * Lived in three columns on user_stats, so every set synced from the phone
 * rewrote the user's lifetime-totals row, and its JSONB, under the same lock
 * completion takes to add a workout to those totals. `version` is the
 * compare-and-set counter a PATCH must match; it mirrors `data.version`.
 */
export const activeWorkouts = pgTable('active_workouts', {
  userId: text('user_id').primaryKey().references(() => users.id, { onDelete: 'cascade' }),
  templateId: text('template_id').notNull(),
  data: jsonb('data').$type<ActiveWorkoutSessionData>().notNull(),
  startedAt: timestamp('started_at', { withTimezone: true }).notNull(),
  version: integer('version').notNull().default(1),
  updatedAt: timestamp('updated_at', { withTimezone: true }).notNull().defaultNow().$onUpdate(() => new Date()),
});

export const monthlyStats = pgTable(
  'monthly_stats',
  {
    id: uuid('id').primaryKey().defaultRandom(),
    userId: text('user_id').notNull().references(() => users.id, { onDelete: 'cascade' }),
    year: integer('year').notNull(),
    month: integer('month').notNull(),
    workoutsCount: integer('workouts_count').notNull().default(0),
    volume: doublePrecision('volume').notNull().default(0),
    trainingHours: doublePrecision('training_hours').notNull().default(0),
    createdAt: timestamp('created_at', { withTimezone: true }).notNull().defaultNow(),
    updatedAt: timestamp('updated_at', { withTimezone: true }).notNull().defaultNow().$onUpdate(() => new Date()),
  },
  (table) => [
    unique('monthly_stats_user_year_month').on(table.userId, table.year, table.month),
  ],
);

/**
 * Dedupe record for offline-replayed writes.
 *
 * A workout completed with no signal is queued in the client's outbox and
 * retried later; a request that timed out may also have succeeded server-side.
 * Both cases can deliver the same completion twice. The client sends a stable
 * Idempotency-Key, we record it here alongside the original response, and a
 * repeat replays that response instead of logging a second workout.
 */
export const idempotencyKeys = pgTable(
  'idempotency_keys',
  {
    id: uuid('id').primaryKey().defaultRandom(),
    key: text('key').notNull(),
    userId: text('user_id').notNull().references(() => users.id, { onDelete: 'cascade' }),
    endpoint: text('endpoint').notNull(),
    /** The original success payload, replayed verbatim on a repeat. */
    response: jsonb('response'),
    createdAt: timestamp('created_at', { withTimezone: true }).notNull().defaultNow(),
  },
  (table) => [
    // Per user, so one person's key cannot collide with another's, and per
    // endpoint, as the lookups are: a key first used elsewhere would otherwise
    // read as "already in flight" and the workout behind it be dropped.
    unique('idempotency_keys_user_endpoint_key').on(table.userId, table.endpoint, table.key),
    index('idempotency_keys_created_at_idx').on(table.createdAt),
  ],
);

/**
 * Web Push endpoints, one row per browser/device. Subscriptions expire and get
 * rotated by the browser, so rows are replaced on conflict and deleted when the
 * push service reports them gone (404/410).
 */
export const pushSubscriptions = pgTable(
  'push_subscriptions',
  {
    id: uuid('id').primaryKey().defaultRandom(),
    userId: text('user_id').notNull().references(() => users.id, { onDelete: 'cascade' }),
    /** Push service URL — unique per device, so it is the natural key. */
    endpoint: text('endpoint').notNull().unique(),
    p256dh: text('p256dh').notNull(),
    auth: text('auth').notNull(),
    userAgent: text('user_agent'),
    createdAt: timestamp('created_at', { withTimezone: true }).notNull().defaultNow(),
    lastUsedAt: timestamp('last_used_at', { withTimezone: true }),
  },
  (table) => [index('push_subscriptions_user_id_idx').on(table.userId)],
);

/**
 * One row per completed set, written alongside the session's JSON.
 *
 * `performanceData` stays the record of what happened, but every per-exercise
 * question ("last time", "how has my bench moved") used to pull that blob for
 * the latest N sessions and filter it in JavaScript — bounded scans that
 * silently missed anything older. These rows answer the same questions with an
 * index. They are derived: `syncSetEntries` rewrites a session's rows from its
 * JSON whenever the session is completed or edited, and they go with it.
 */
export const setEntries = pgTable(
  'set_entries',
  {
    id: uuid('id').primaryKey().defaultRandom(),
    sessionId: uuid('session_id').notNull().references(() => workoutSessions.id, { onDelete: 'cascade' }),
    userId: text('user_id').notNull().references(() => users.id, { onDelete: 'cascade' }),
    /** Canonical library key (see canonicalExerciseKey). */
    exerciseKey: text('exercise_key').notNull(),
    /** Position of the exercise in the session, then of the set in it. */
    exerciseIndex: integer('exercise_index').notNull(),
    setIndex: integer('set_index').notNull(),
    reps: integer('reps'),
    weight: doublePrecision('weight'),
    durationSeconds: doublePrecision('duration_seconds'),
    distance: doublePrecision('distance'),
    rpe: doublePrecision('rpe'),
    perSide: boolean('per_side').notNull().default(false),
    /** reps × weight × the per-side multiplier, as the session counted it. */
    volume: doublePrecision('volume').notNull().default(0),
    /** Copied from the session so history needs no join. */
    performedAt: timestamp('performed_at', { withTimezone: true }).notNull(),
  },
  (table) => [
    index('set_entries_session_idx').on(table.sessionId),
    index('set_entries_user_exercise_idx').on(table.userId, table.exerciseKey, table.performedAt.desc()),
  ],
);

/**
 * One row per signed-in app install. The app holds the raw token; only its
 * SHA-256 is stored, so a database leak cannot be replayed. Revoking a device
 * deletes its row, and the next request it makes is a 401.
 *
 * Replaces handing the app the browser's Auth.js cookie: that expired on the
 * JWT's schedule, could not be revoked one device at a time, and signed every
 * phone out together.
 */
export const deviceTokens = pgTable(
  'device_tokens',
  {
    id: uuid('id').primaryKey().defaultRandom(),
    userId: text('user_id').notNull().references(() => users.id, { onDelete: 'cascade' }),
    tokenHash: text('token_hash').notNull().unique(),
    /** What the app called itself at sign-in, e.g. "Phil's iPhone". */
    name: text('name').notNull(),
    createdAt: timestamp('created_at', { withTimezone: true }).notNull().defaultNow(),
    lastUsedAt: timestamp('last_used_at', { withTimezone: true }),
  },
  (table) => [index('device_tokens_user_id_idx').on(table.userId)],
);

/**
 * Lifts a person adds that the built-in library lacks. Workouts store the
 * exercise by name, as they do for library lifts, so a custom exercise's
 * history survives deleting its definition here; deleting only removes it
 * from the picker.
 */
export const userExercises = pgTable(
  'user_exercises',
  {
    id: uuid('id').primaryKey().defaultRandom(),
    userId: text('user_id').notNull().references(() => users.id, { onDelete: 'cascade' }),
    name: text('name').notNull(),
    /** exerciseSlug(name): unique per person, so "Zercher squat" can't be added twice. */
    slug: text('slug').notNull(),
    muscles: text('muscles').array().notNull().default(sql`'{}'::text[]`),
    equipment: text('equipment').array().notNull().default(sql`'{}'::text[]`),
    exerciseType: text('exercise_type').notNull().default('strength'),
    perSide: boolean('per_side').notNull().default(false),
    createdAt: timestamp('created_at', { withTimezone: true }).notNull().defaultNow(),
  },
  (table) => [unique('user_exercises_user_slug').on(table.userId, table.slug)],
);

/**
 * Apple Push Notification service tokens, one per signed-in app install.
 * Tied to the install's device token, so signing a device out (deleting its
 * deviceTokens row) also stops its notifications.
 */
export const apnsRegistrations = pgTable('apns_registrations', {
  id: uuid('id').primaryKey().defaultRandom(),
  deviceId: uuid('device_id').notNull().unique().references(() => deviceTokens.id, { onDelete: 'cascade' }),
  userId: text('user_id').notNull().references(() => users.id, { onDelete: 'cascade' }),
  /** The hex token iOS hands the app; it changes on reinstall and restore. */
  token: text('token').notNull(),
  /** Debug builds talk to the sandbox, App Store and TestFlight to production. */
  environment: text('environment').notNull().default('production'),
  updatedAt: timestamp('updated_at', { withTimezone: true }).notNull().defaultNow().$onUpdate(() => new Date()),
}, (table) => [index('apns_registrations_user_id_idx').on(table.userId)]);

// Relations
/**
 * A cheer from one person for another's finished workout. One each: changing
 * it replaces it.
 */
export const workoutReactions = pgTable(
  'workout_reactions',
  {
    sessionId: uuid('session_id').notNull().references(() => workoutSessions.id, { onDelete: 'cascade' }),
    userId: text('user_id').notNull().references(() => users.id, { onDelete: 'cascade' }),
    /** One of REACTIONS in lib/reactions.ts. */
    kind: text('kind').notNull(),
    createdAt: timestamp('created_at', { withTimezone: true }).notNull().defaultNow(),
  },
  (table) => [
    primaryKey({ columns: [table.sessionId, table.userId] }),
    index('workout_reactions_user_id_idx').on(table.userId),
  ],
);

export const usersRelations = relations(users, ({ many, one }) => ({
  workoutTemplates: many(workoutTemplates),
  workoutSessions: many(workoutSessions),
  userStats: one(userStats),
  monthlyStats: many(monthlyStats),
  pushSubscriptions: many(pushSubscriptions),
}));

export const pushSubscriptionsRelations = relations(pushSubscriptions, ({ one }) => ({
  user: one(users, { fields: [pushSubscriptions.userId], references: [users.id] }),
}));

export const workoutTemplatesRelations = relations(workoutTemplates, ({ one, many }) => ({
  user: one(users, { fields: [workoutTemplates.userId], references: [users.id] }),
  sessions: many(workoutSessions),
}));

export const workoutSessionsRelations = relations(workoutSessions, ({ one }) => ({
  user: one(users, { fields: [workoutSessions.userId], references: [users.id] }),
  workoutTemplate: one(workoutTemplates, { fields: [workoutSessions.workoutTemplateId], references: [workoutTemplates.id] }),
}));

export const userStatsRelations = relations(userStats, ({ one }) => ({
  user: one(users, { fields: [userStats.userId], references: [users.id] }),
}));

export const monthlyStatsRelations = relations(monthlyStats, ({ one }) => ({
  user: one(users, { fields: [monthlyStats.userId], references: [users.id] }),
}));

/**
 * Template ids. Was a home-made "cuid" from Date.now() and eight characters
 * of Math.random(): guessable, and two templates created in the same
 * millisecond had about one chance in 2.8 trillion of sharing an id, with
 * no check. Existing ids keep their old form; the column is text.
 */
function createId(): string {
  return crypto.randomUUID();
}
