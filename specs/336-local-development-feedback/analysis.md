# Consistency review

## Synthetic isolation

The local profile owns disposable state. PostgreSQL, Kratos and the mail sink
share a private network. A fixed bridge provides the two loopback endpoints
needed by local host processes. The API rejects FCM configuration and has no
external push worker. Local device features use synthetic coordinates and
in-app previews. Existing production paths retain their behavior.

Payment and ownership evidence is stored next to payout state under the same
process lock. Atomic writes preserve readback across restarts. The selected
profile reset removes these files. Local synthetic accounts use the reserved
`example.invalid` domain. Password breach checks are disabled for this
isolated profile to avoid external requests.

The profile reset removes server-side synthetic state. Browser storage and
device application caches can remain on the device until cleared separately.
Account-scoped recovery is still checked against the current identity.

Before the test files were removed, the isolated Docker test passed with the private network, loopback bridge,
synthetic registration and rejection of a non-synthetic email. The rebuilt
development profile passed all eight runtime checks. A Customer Web browser
check used the synthetic location with device geolocation blocked and no
external requests observed. All four application type checks passed.
The Go race detector could not run on this host because a C compiler is
unavailable. Ordinary Go tests include concurrent request coverage.

## Local reset and migration updates

The current workflow resets a selected local profile without confirmation and
ignores legacy preservation markers. Startup regenerates the migration checksum
inventory. Changed applied history requires a local reset before rebuilding.
The focused development-tool tests cover profile isolation, interrupted resets,
symlink and volume ownership checks, and checksum regeneration. An isolated
Docker volume test also confirmed that resetting one profile leaves its sibling
unchanged. Earlier evidence below describes the historical workflow.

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

## Connection recovery

The Android launcher-only setting caused the launcher screen on icon tap.
The generated Android manifests now contain a role-specific default Metro URL
and allow the last project to launch. These settings require a new native
development build before installed clients can use them. Expo configuration
introspection passed for all three roles. Existing clients still launch through
the development command.

Air stopped the API after a failed build. The development build now keeps the
previous verified process running until a successful build is available.
Cold starts validate the binary and applied-schema fingerprints. An isolated
Air run verified that a failed build retained the same process and a later
successful edit reloaded it. The Android bridge checks reverse mappings after
reconnection and refuses to overwrite conflicting mappings. Focused tests
cover both cases.

An actual ADB test removed and restored an unused test mapping through the
bridge. After the development reset, deep links displayed the Customer,
Merchant and Captain applications on the connected Android device. This
does not verify opening the old binaries from their icons.

The development database had an applied migration whose source was changed.
With the owner's confirmation, only the isolated development environment was
reset and rebuilt from all 336 current migrations. Both startup and repeated
startup passed the eight runtime smoke checks. Repeated startup reused the
same service processes, requested all three Android launches and restored all
five reverse mappings. Full native icon launch remains unverified until the
qualified native builds are installed. A successful API reload may still
briefly interrupt requests.

All 183 development tool tests and `pnpm run check:live` passed. The 100x
checks cover reset, mobile launch and the API build/schema invariant. The API
invariant check caught its seeded schema-verification defect.

The Android and iOS native source generation check passed for all three roles,
including the generated Android launcher metadata. The owner authorized EAS
development builds with zero spending. EAS reported the Free plan's Android
quota exhausted and rejected the first build. No build was queued and no paid
plan or signing change was made. The reported quota resets on 2027-01-01.
The installed clients still need the new development binaries for icon launch
verification. Retry with existing credentials on the Free plan after reset.
