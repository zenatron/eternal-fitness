import { runForgeNudges } from '@/lib/workout/forgeNudge';

/**
 * Node-only start-up work, loaded by instrumentation.ts. Starts the forge
 * nudge loop: every half hour, warn anyone whose forge is about to go out
 * (lib/workout/forgeNudge.ts). Off with FORGE_NUDGES=off, and a no-op when no
 * push channel is configured.
 */
if (process.env.FORGE_NUDGES !== 'off') {
  const run = () =>
    runForgeNudges()
      .then((n) => { if (n > 0) console.log(`Forge nudges sent: ${n}`); })
      .catch((error) => console.error('Forge nudge run failed:', error));

  // A minute after boot, so migrations and the first requests come first.
  setTimeout(run, 60_000).unref();
  setInterval(run, 30 * 60_000).unref();
}
