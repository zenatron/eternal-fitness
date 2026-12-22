ALTER TABLE "users" ADD COLUMN "training_setup" jsonb;--> statement-breakpoint
CREATE TABLE "workout_reactions" (
	"session_id" uuid NOT NULL,
	"user_id" text NOT NULL,
	"kind" text NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "workout_reactions_session_id_user_id_pk" PRIMARY KEY("session_id","user_id")
);--> statement-breakpoint
ALTER TABLE "workout_reactions" ADD CONSTRAINT "workout_reactions_session_id_workout_sessions_id_fk" FOREIGN KEY ("session_id") REFERENCES "public"."workout_sessions"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "workout_reactions" ADD CONSTRAINT "workout_reactions_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
CREATE INDEX "workout_reactions_user_id_idx" ON "workout_reactions" USING btree ("user_id");--> statement-breakpoint
ALTER TABLE "idempotency_keys" DROP CONSTRAINT "idempotency_keys_user_key";--> statement-breakpoint
ALTER TABLE "idempotency_keys" ADD CONSTRAINT "idempotency_keys_user_endpoint_key" UNIQUE("user_id","endpoint","key");
