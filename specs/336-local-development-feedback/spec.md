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
- A local reset removes the selected profile's synthetic state and volume
  without an approval flag. An interrupted reset blocks that profile's startup
  until the reset completes. Other profiles remain unchanged.
- Local startup refreshes migration checksums from current SQL. Changed applied
  migrations can be used after resetting the local profile.
- Restore missing Android reverse mappings after an authorized device reconnects
  while mobile development is running. Do not replace conflicting mappings.
- Configure each Android development client to reopen its own Metro server
  from its icon in the next native build.
- Keep the last verified API running through failed source builds. Never launch
  a binary whose recorded schema differs from the applied schema.

## Synthetic service isolation

- Local accounts use `@example.invalid`. Recovery mail stays in the local sink.
- The database and identity service use a private Docker network. A fixed local
  bridge publishes only their loopback endpoints.
- Local applications use synthetic positions and previews, with in-app
  notifications. They do not register for FCM or send locations to map providers.
- Payment, ownership and payout fixtures survive simulator restarts and are
  removed with the selected local profile on reset.
- Production behavior and financial, permission and custody rules remain
  unchanged.
