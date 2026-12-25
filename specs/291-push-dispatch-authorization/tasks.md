# Tasks

- [x] Verify revoked, rotated, expired and stale claims against real SQL.
- [x] Fence dispatch and bound abandoned lease retries.
- [x] Verify worker and migration recovery checks.

## Evidence

The PostgreSQL fixture checks current grant revocation, token rotation,
device removal, expired leases and exhausted attempts. It runs on the matching
v96 schema with the candidate functions installed in a rolled-back transaction.
The full locked migration run applied the current migration chain and passed
570 checks in approximately 365 seconds. The initial attempt to run the
historical fixture against the latest schema failed on a removed privilege.
The fixture now runs against its matching schema.

Go worker tests verify that denied and unavailable authorization prevent provider
calls. Live and fast checks passed. The race detector could not run because
the host lacks a C compiler. Actual FCM and native device delivery remain
unverified. Revocation after dispatch cannot recall an in-flight request.

## Unknown response and duplicate display

- [x] Reuse a stable per-job Android notification tag on retry.
- [x] Exercise a lost HTTP response, same-job retry and distinct-job tags with a local provider.
- [x] Reject malformed successful responses and verify SQL backoff, stale leases and exhaustion.
- [ ] Verify Android notification replacement and dismissal on an authorized physical device.

The focused Go package test passed in 0.60 seconds. The SQL fixture passed
against v96 with the v259 candidate installed in a rolled-back transaction in
4 seconds, including migration setup. The 100x bounded property check ran in
an isolated copy and caught its one seeded tag defect. No live FCM call was
made. The device behavior and actual delivery remain unverified.
