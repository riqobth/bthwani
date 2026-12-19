# Customer PWA verification

Build with `pnpm --filter @bthwani/customer build:web`, then run
`node tests/journeys/customer-pwa/verify.cjs` with Google Chrome installed.
The test serves the export on an isolated loopback origin and uses a temporary
Chrome profile. It checks installability, the installation button, cache
contents, offline deep-link fallback and online recovery.

Serve the Customer export at the origin root over HTTPS. Route application
paths such as `/store/123` to `index.html` while returning real 404s for missing
static files. Serve `/sw.js` with revalidation enabled and the manifest as
`application/manifest+json`. Increment the cache version in `public/sw.js`
when changing the offline page. The worker is disabled in Metro development.
Only the public offline page is cached. Browsing live catalogues and submitting
orders still require a connection. Native builds are unaffected.
