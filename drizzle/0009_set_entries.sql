CREATE TABLE "set_entries" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"session_id" uuid NOT NULL,
	"user_id" text NOT NULL,
	"exercise_key" text NOT NULL,
	"exercise_index" integer NOT NULL,
	"set_index" integer NOT NULL,
	"reps" integer,
	"weight" double precision,
	"duration_seconds" double precision,
	"distance" double precision,
	"rpe" double precision,
	"per_side" boolean DEFAULT false NOT NULL,
	"volume" double precision DEFAULT 0 NOT NULL,
	"performed_at" timestamp with time zone NOT NULL
);
--> statement-breakpoint
ALTER TABLE "set_entries" ADD CONSTRAINT "set_entries_session_id_workout_sessions_id_fk" FOREIGN KEY ("session_id") REFERENCES "public"."workout_sessions"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "set_entries" ADD CONSTRAINT "set_entries_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
CREATE INDEX "set_entries_session_idx" ON "set_entries" USING btree ("session_id");--> statement-breakpoint
CREATE INDEX "set_entries_user_exercise_idx" ON "set_entries" USING btree ("user_id","exercise_key","performed_at" DESC NULLS LAST);
