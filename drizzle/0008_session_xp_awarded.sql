-- What completing each session awarded in XP, so deleting it takes back
-- exactly that even after the rates change. Null for older sessions, which
-- fall back to the rates they were awarded under (lib/xp legacyWorkoutXP).
--
-- Hand-written and idempotent like 0006 and 0007.

ALTER TABLE "workout_sessions" ADD COLUMN IF NOT EXISTS "xp_awarded" integer;
