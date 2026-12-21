# Tasks

- [x] Implement atomic central untracked assembly and linked movement evidence.
- [x] Integrate owner-scoped HTTP, client and Merchant confirmation and recovery.
- [x] Verify shared stock, held stock, tracked lots, permissions, concurrent writes and retries.
- [x] Verify the affected browser journey and migration upgrade.

## Evidence

The isolated migration verifier passed 385 checks through v188. The additional
PostgreSQL checkout and assembly concurrency probe passed independently with
the recipe, publication and assembly concurrency probes. The SQL fixture
covers tracked lots, held reservations, shared physical stock, scope and replay.

The Merchant and Customer Chrome journey passed publication and withdrawal,
then assembly with a lost response, reload, exact retry and stock readback.
Go tests, client tests, affected typechecks, Merchant Web export,
`check:live` and `check:fast` passed. The full verifier started before the
checkout concurrency probe was added, so that probe has separate evidence.

Assembly of tracked input lots or branch stock remains outside this contract.
Fresh-context independent review and native device assembly acceptance remain
unverified.
