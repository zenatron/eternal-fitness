FROM oven/bun:1 AS base
WORKDIR /app

FROM base AS builder
COPY package.json bun.lock ./
RUN bun install --frozen-lockfile
COPY . .
ENV NEXT_TELEMETRY_DISABLED=1

# No build args: the image carries no environment-specific configuration. The
# VAPID public key is served to the browser at runtime by GET /api/push/subscribe
# rather than inlined here, so the same image runs against any environment and
# rotating the keypair is a restart rather than a rebuild.
RUN bun run build

FROM base AS runner
WORKDIR /app

ENV NODE_ENV=production
ENV NEXT_TELEMETRY_DISABLED=1

RUN groupadd -r -g 1001 nodejs && \
    useradd -r -u 1001 -g nodejs nextjs

COPY --from=builder /app/public ./public
COPY --from=builder --chown=nextjs:nodejs /app/.next/standalone ./
COPY --from=builder --chown=nextjs:nodejs /app/.next/static ./.next/static
COPY --from=builder --chown=nextjs:nodejs /app/drizzle ./drizzle
COPY --from=builder --chown=nextjs:nodejs /app/drizzle.config.ts ./drizzle.config.ts
COPY --from=builder --chown=nextjs:nodejs /app/scripts ./scripts
# The maintenance scripts (db:rebuild-personal-records and friends) import app
# code from src/ through the @/ alias, which the standalone bundle doesn't
# carry. Ship the source and tsconfig.json so `docker exec ... bun run db:*`
# resolves them. Source only, ~2 MB; the server never reads it.
COPY --from=builder --chown=nextjs:nodejs /app/src ./src
COPY --from=builder --chown=nextjs:nodejs /app/tsconfig.json ./tsconfig.json
# The standalone bundle carries its own runtime dependencies in
# .next/standalone/node_modules. The scripts run outside that bundle, and these
# two packages (neither has dependencies) are all they import, so ship them and
# not the whole node_modules: that was 178 MB per platform, uploaded again on
# every release. A script that needs another package needs a line here.
COPY --from=builder --chown=nextjs:nodejs /app/node_modules/drizzle-orm ./node_modules/drizzle-orm
COPY --from=builder --chown=nextjs:nodejs /app/node_modules/postgres ./node_modules/postgres
# Next's image optimizer uses its own, older sharp, and the tracer leaves that
# copy's native library out. Without it /_next/image quietly serves originals.
COPY --from=builder --chown=nextjs:nodejs /app/node_modules/next/node_modules/sharp ./node_modules/next/node_modules/sharp
COPY --from=builder --chown=nextjs:nodejs /app/package.json ./package.json

USER nextjs

EXPOSE 3000

ENV PORT=3000
ENV HOSTNAME=0.0.0.0

# /api/health runs SELECT 1 and is exempt from auth and rate limiting. It used
# to probe /api/auth/check, whose shared rate limit anyone could exhaust —
# turning the probe into a 429 and the container "unhealthy". Bun does the
# request, so the image needs no apt packages and no Debian mirror to build.
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
  CMD ["bun", "-e", "const r = await fetch('http://127.0.0.1:3000/api/health').catch(() => null); process.exit(r?.ok ? 0 : 1)"]

ENTRYPOINT ["sh", "./scripts/entrypoint.sh"]
