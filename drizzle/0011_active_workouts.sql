CREATE TABLE "active_workouts" (
	"user_id" text PRIMARY KEY NOT NULL,
	"template_id" text NOT NULL,
	"data" jsonb NOT NULL,
	"started_at" timestamp with time zone NOT NULL,
	"version" integer DEFAULT 1 NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
ALTER TABLE "active_workouts" ADD CONSTRAINT "active_workouts_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
-- Carry over every workout in progress before the old columns go. Rows from
-- before versioning have no version in their JSON; they read as 1, as the
-- PATCH handler always treated them.
INSERT INTO "active_workouts" ("user_id", "template_id", "data", "started_at", "version")
SELECT
	"user_id",
	"active_workout_id",
	"active_workout_data",
	COALESCE("active_workout_started_at", now()),
	COALESCE(NULLIF("active_workout_data" ->> 'version', '')::integer, 1)
FROM "user_stats"
WHERE "active_workout_id" IS NOT NULL AND "active_workout_data" IS NOT NULL;--> statement-breakpoint
ALTER TABLE "user_stats" DROP COLUMN "active_workout_id";--> statement-breakpoint
ALTER TABLE "user_stats" DROP COLUMN "active_workout_data";--> statement-breakpoint
ALTER TABLE "user_stats" DROP COLUMN "active_workout_started_at";