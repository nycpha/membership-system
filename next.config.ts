import { withSentryConfig } from "@sentry/nextjs";
import type { NextConfig } from "next";

// Baseline security headers for every response. No full Content-Security-Policy
// yet (Stripe, Sentry and Google sign-in each need script/frame allowances that
// would have to be enumerated and tested); frame-ancestors alone stops clickjacking
// of the admin and payment pages.
const securityHeaders = [
  { key: 'Content-Security-Policy', value: "frame-ancestors 'self'" },
  { key: 'X-Frame-Options', value: 'SAMEORIGIN' },
  { key: 'X-Content-Type-Options', value: 'nosniff' },
  { key: 'Referrer-Policy', value: 'strict-origin-when-cross-origin' },
  { key: 'Strict-Transport-Security', value: 'max-age=63072000; includeSubDomains' },
  { key: 'Permissions-Policy', value: 'camera=(), microphone=(), geolocation=()' },
]

const nextConfig: NextConfig = {
  async headers() {
    return [{ source: '/:path*', headers: securityHeaders }]
  },
  env: {
    // Inlined at build time so instrumentation-client.ts can tag Sentry events
    // with the real deployment environment. Relying on the "Automatically
    // expose System Environment Variables" project toggle for this would be
    // silent and easy to leave off; setting it here works unconditionally,
    // since VERCEL_ENV is always present in the build step regardless of
    // that toggle (which only governs its default NEXT_PUBLIC_ exposure).
    NEXT_PUBLIC_VERCEL_ENV: process.env.VERCEL_ENV,
  },
  webpack: (config) => {
    // Suppress Supabase realtime warnings
    config.ignoreWarnings = [
      {
        module: /node_modules\/@supabase\/realtime-js/,
        message: /Critical dependency: the request of a dependency is an expression/,
      },
    ];
    
    return config;
  },
};

export default withSentryConfig(nextConfig, {
  // For all available options, see:
  // https://github.com/getsentry/sentry-webpack-plugin#options
  
  org: process.env.SENTRY_ORG,
  project: process.env.SENTRY_PROJECT,
  
  // Only print logs for uploading source maps in CI
  silent: !process.env.CI,
  
  // For all available options, see:
  // https://docs.sentry.io/platforms/javascript/guides/nextjs/manual-setup/
  
  // Upload a larger set of source maps for prettier stack traces (increases build time)
  widenClientFileUpload: true,

  // Uploads source maps to Sentry for readable stack traces (requires
  // SENTRY_AUTH_TOKEN; falls back to no-op with a warning if it's unset).
  // Uploaded maps are deleted from the build output afterward by default,
  // so they are never served publicly.
});
