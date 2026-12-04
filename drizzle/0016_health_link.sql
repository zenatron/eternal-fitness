ALTER TABLE "workout_sessions" ADD COLUMN "health_workout_id" text;--> statement-breakpoint
ALTER TABLE "workout_sessions" ADD COLUMN "health_source" text;--> statement-breakpoint
ALTER TABLE "workout_sessions" ADD COLUMN "active_calories" double precision;--> statement-breakpoint
ALTER TABLE "workout_sessions" ADD COLUMN "avg_heart_rate" double precision;--> statement-breakpoint
ALTER TABLE "workout_sessions" ADD COLUMN "max_heart_rate" double precision;--> statement-breakpoint
CREATE UNIQUE INDEX "workout_sessions_user_health_workout_idx" ON "workout_sessions" USING btree ("user_id","health_workout_id") WHERE health_workout_id IS NOT NULL;