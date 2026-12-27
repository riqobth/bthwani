# Local development feedback

## Outcome

Developers can update the running product, check a completed change and prepare
it for integration with a short, repeatable local feedback loop.

## Acceptance

- Use native live refresh and a scoped save watcher for formatting, lint and
  type diagnostics.
- Reuse focused checks for changes and provide a read-only smoke check of selected
  running applications, the API, identity and database-backed public reads.
- Report stopped or unavailable services and invalid responses as failures.
  Never start, reset or modify the development environment as part of a check.
- Keep broader builds, required tests and security checks available at integration
  readiness, with independent CI and risk-based scope.

## Stable daily environment

- `./dev live up all` selects the same development state on every invocation.
  Legacy profile-selection files cannot redirect daily commands.
- Serve all four Web applications and the three mobile Metro clients. Request
  each installed Android development client on authorized devices, leaving
  Customer foregrounded when selected.
- Preserve data on ordinary stop and restart. Explicit test profiles remain
  isolated and share the development ports.
- A confirmed development reset removes only its synthetic state and volume.
  An interrupted reset blocks startup until explicitly retried.
- Restore missing Android reverse mappings after an authorized device reconnects
  while mobile development is running. Do not replace conflicting mappings.
- Configure each Android development client to reopen its own Metro server
  from its icon in the next native build.
- Keep the last verified API running through failed source builds. Never launch
  a binary whose recorded schema differs from the applied schema.
