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

## Stable development lifecycle

Use the fixed `development` profile for every ordinary command. Keep explicit
profiles for isolated tests. Reset the selected local profile without a
confirmation flag, using the lifecycle lock and an interruption marker. Request each installed
Android client after forwarding the selected Metro and API ports. Verify the
default selection, reset boundaries and recovery in isolated tests and repeat
startup against the real local environment.
Refresh the migration checksum manifest from SQL on local startup. Reset the
selected local profile when applied history has changed.

## Connection recovery

Supervise ADB reverse mappings with the existing development lifecycle. Configure
the Expo dev launcher with each role's fixed Metro address and verify the
generated Android manifest. Publish API builds atomically with a binary and
applied-schema record. Preserve the running process after a failed build and
allow Air to retry on the next source edit.

## Synthetic isolation

Keep the existing local profile and use a fixed TCP bridge for loopback
access to the private services. Reuse the local app endpoints to select
synthetic device behavior. Persist payment evidence beside payout state.
Verify the boundary with a disposable Compose project, provider restarts
and focused application checks.
