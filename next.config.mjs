import withSerwistInit from '@serwist/next';

/**
 * Serwist compiles src/app/sw.ts into public/sw.js and injects the precache
 * manifest. Disabled in development: the worker's caching makes hot reload
 * unreliable, and it is not compatible with Turbopack's dev server.
 */
const withSerwist = withSerwistInit({
  swSrc: 'src/app/sw.ts',
  swDest: 'public/sw.js',
  disable: process.env.NODE_ENV === 'development',
  // The offline fallback must be in the precache or it is unreachable exactly
  // when it is needed.
  additionalPrecacheEntries: [{ url: '/offline', revision: null }],
  reloadOnOnline: false,
});

/** @type {import('next').NextConfig} */
const nextConfig = {
  output: 'standalone',
  compiler: {
    removeConsole:
      process.env.NODE_ENV === 'production' ? { exclude: ['error'] } : false,
  },
  // Extra hostnames that reach the dev server (e.g. an ngrok tunnel for testing
  // the PWA on a phone). Configured via env so personal hostnames stay out of
  // the repo; comma-separated, and Next always allows localhost.
  allowedDevOrigins: process.env.DEV_ORIGINS
    ? process.env.DEV_ORIGINS.split(',').map((origin) => origin.trim())
    : [],
  experimental: {
    // Rewrites barrel imports into deep per-icon imports. These packages export
    // thousands of components from a single index, and without this a single
    // `import { PlusIcon }` pulls a large chunk of the library into the bundle.
    optimizePackageImports: [
      '@heroicons/react/24/outline',
      '@heroicons/react/24/solid',
      '@heroicons/react/20/solid',
      'framer-motion',
    ],
  },
  /*
   * /api/v1 is the stable contract for the iOS app: every response is
   * { data } or { error: { message, details } }. Today it is the same handlers
   * as /api; when a route has to change shape, the old shape stays on v1 and
   * the new one goes on v2, so phones that have not updated keep working
   * against a newer server.
   */
  async rewrites() {
    return [{ source: '/api/v1/:path*', destination: '/api/:path*' }];
  },
  async headers() {
    return [
      {
        // Baseline hardening: no framing (clickjacking), no MIME sniffing, and
        // no referrer leak on outbound links. A strict CSP is deliberately not
        // set yet — Next's inline bootstrap scripts and the pre-paint theme
        // script would need nonces, which is its own piece of work.
        source: '/:path*',
        headers: [
          { key: 'X-Frame-Options', value: 'DENY' },
          { key: 'X-Content-Type-Options', value: 'nosniff' },
          { key: 'Referrer-Policy', value: 'strict-origin-when-cross-origin' },
          { key: 'Permissions-Policy', value: 'camera=(), microphone=(), geolocation=()' },
        ],
      },
      {
        // The worker must be re-fetched on every load or a bad deploy is
        // permanently sticky. It also needs root scope to control the whole app.
        source: '/sw.js',
        headers: [
          { key: 'Cache-Control', value: 'no-cache, no-store, must-revalidate' },
          { key: 'Service-Worker-Allowed', value: '/' },
        ],
      },
      {
        source: '/manifest.webmanifest',
        headers: [
          { key: 'Content-Type', value: 'application/manifest+json' },
          { key: 'Cache-Control', value: 'public, max-age=3600' },
        ],
      },
      {
        // Content-hashed and safe to keep forever.
        source: '/icons/:path*',
        headers: [
          { key: 'Cache-Control', value: 'public, max-age=31536000, immutable' },
        ],
      },
      {
        source: '/splash/:path*',
        headers: [
          { key: 'Cache-Control', value: 'public, max-age=31536000, immutable' },
        ],
      },
    ];
  },
};

export default withSerwist(nextConfig);
