/**
 * Runs once when the server starts. The import sits inside the runtime check
 * so the edge build drops it: the nudge job needs the database and web-push.
 */
export async function register() {
  if (process.env.NEXT_RUNTIME === 'nodejs') {
    await import('./instrumentation-node');
  }
}
