# Plan

Reuse Metro, Vite, Air, Biome, TypeScript and the existing change-aware checker.
Add a lightweight source watcher using the existing formatters and compilers. Extend
`./dev live` with a scoped HTTP smoke check against owned running services.
Keep comprehensive runtime, browser and migration acceptance with their existing
owners. Document the three levels in DEVELOPMENT.

## Verification

Exercise smoke responses against a temporary loopback HTTP server, including
invalid JSON, failed status, redirects and stopped services. Run focused tool
tests and the applicable local checks. Verify a real live profile when available.
