# Expo PWA verification

Build the selected app with `pnpm --filter @bthwani/customer build:web`,
`pnpm --filter @bthwani/merchant build:web` or `pnpm --filter @bthwani/operator build:web` or `pnpm --filter @bthwani/captain build:web`.
With Google Chrome installed, run
`node tests/journeys/pwa/verify.cjs customer` or replace `customer` with
`merchant`, `operator` or `captain`. The test serves the export on loopback with a temporary Chrome
profile. It checks installation, cache contents, offline navigation and recovery.

Serve each export at the root of its own HTTPS origin. Route application
paths to `index.html` while returning 404 for missing static files. Serve
`/sw.js` with revalidation and the manifest as `application/manifest+json`.
Increment the app's cache version in `public/sw.js` when changing its offline
page. Workers are disabled in Metro and Vite development. Only the public offline page
is cached. Account, order, inventory and other live data require connectivity.
