#!/bin/sh
set -e

MAX_RETRIES=30
RETRY_INTERVAL=2
retry=0

echo "Waiting for database to be ready..."
# Into the log and then printed, never piped to tee: a pipeline reports tee's
# exit status, so a failed migration would count as done and the app would start
# on an old schema.
migrate() {
  status=0
  bun run scripts/migrate.ts > /tmp/migrate.log 2>&1 || status=$?
  cat /tmp/migrate.log
  return $status
}

until migrate; do
  # A cold compose start needs retries while Postgres boots. A DETERMINISTIC
  # failure (bad SQL, dirty migration state) is not going to heal — retrying
  # it 30 times under restart=unless-stopped meant an invisible 60s×∞ crash
  # loop instead of a fast, loud halt. Connection failures retry; anything
  # else fails immediately.
  if ! grep -qiE "ECONNREFUSED|ECONNRESET|ETIMEDOUT|ENOTFOUND|EAI_AGAIN|CONNECT_TIMEOUT|CONNECTION_CLOSED|connection.*(refused|timeout)|database system is (starting up|shutting down|in recovery)" /tmp/migrate.log; then
    echo "Migration failed with a non-connection error; not retrying."
    exit 1
  fi
  retry=$((retry + 1))
  if [ $retry -ge $MAX_RETRIES ]; then
    echo "Migration failed after $MAX_RETRIES attempts. Check DATABASE_URL and that the database is reachable."
    exit 1
  fi
  echo "Database not ready (attempt $retry/$MAX_RETRIES). Retrying in ${RETRY_INTERVAL}s..."
  sleep $RETRY_INTERVAL
done

# Derived rows for sessions saved before set_entries existed. A failure here
# only leaves older history out of the per-exercise views, so it warns and
# carries on rather than keeping the app down.
bun run scripts/backfill-set-entries.ts --if-empty || echo "set_entries backfill failed; continuing."

echo "Starting application..."
# The standalone server, not `next start`: Next 15 explicitly refuses
# `next start` against an `output: standalone` build, and it only ever booted
# because next.config.mjs (where the flag lives) is not copied into the
# runner. server.js is the supported entrypoint for this output mode.
exec bun server.js
