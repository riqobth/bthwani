# Consistency review

The local smoke check reads only synthetic loopback services that the selected
profile owns. It does not certify user journeys, authorization or full CI.
Existing focused tests and browser journeys remain responsible for those
behaviors. The watcher formats only saved source files and uses the workspace's
existing tools.
No new dependency, service, persistent data change or deployment is needed.

## Evidence

- The watcher formatted a saved file and completed incremental type checking in an
  isolated fixture. Separate fixtures verified TypeScript errors and Go vet errors
  appear without successful-check output. Tests cover dependency scope and generated files.
- A disposable Operator profile passed identity, payments, database-backed API,
  private API denial and page checks. Checking a stopped app failed as expected.
- Focused Python and Node tests, Biome lint, documentation checks and cached Go
  module verification passed. An uncached, scoped Operator Web build passed with
  the existing Vite chunk-size warning.
- Registry advisory auditing and full product qualification were not run for
  this tooling-only change. Run them when the integration scope requires them.

## Stable development lifecycle

Daily commands now select `development` directly. Explicit test profiles
remain available and share the same ports. The old `active-profile` file is
ignored. Reset affects only development and requires confirmation. The
interruption marker prevents startup with partially reset state.

The running synthetic database and local configuration were copied while
stopped to the fixed development environment. The source volume and state
were retained. Repeated startup and all eight runtime smoke checks passed.
The isolated Docker and systemd reset test stopped its own test unit and removed
its own test volume. All 175 development tool tests passed. Chrome rendered
all four Web entry pages without page errors. Android launch requests succeeded for all three clients,
and recent process logs showed no missing native modules. These diagnostics
do not certify complete native journeys. No iOS simulator or authorized iOS
device was available on the Linux host.

The 100x checks caught one seeded defect for each of the reset and Android
launch properties. `pnpm run check:live` passed six affected checks.
