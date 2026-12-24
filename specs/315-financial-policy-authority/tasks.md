# Tasks

- [x] T001 Specify the Finance boundary and compatibility requirements.
- [x] T002 Implement scoped grants, revisions and immutable receipts in the
  forward migration.
- [x] T003 Replace the legacy write contract with versioned Finance HTTP
  operations and generated bindings.
- [x] T004 Verify database authorization, concurrency, replay and migration.
- [x] T005 Verify affected Operator and HTTP recovery journeys.
- [x] T006 Record measured evidence and remaining acceptance in the owning
  issues.

## Evidence

- `go test ./internal/modules/finance ./cmd/api` passed with the project Go
  toolchain. `go vet` passed for the same packages. Tests cover the strict
  legacy response and denial when Finance observes a suspended Operator after
  the initial HTTP role check.
- An isolated real HTTP, PostgreSQL and Kratos run passed 14 checks in
  12.21 seconds, covering scoped denial, replay, conflict, concurrent writes,
  revocation and durable receipts.
- A fresh PostgreSQL migration to v281 passed the four checks in
  `tools/locked-migrate/financial_policy_concurrency.py`. The checkout check
  observed the previously committed rate while publication was in progress
  and the new rate after commit. Earlier captured terms remained unchanged.
- `python3 -B tools/locked-migrate/verify.py` passed 588 checks. The log
  spanned approximately 573 seconds. The v280 to v281 upgrade preserved
  settings and historical terms without granting authority or creating
  receipts. `backend/database/tests/financial_policy_authority.sql` also
  checks suspension denies read, publication and replay while preserving the
  setting and receipts. The run verified cleanup of its container and volumes.
  Operator browser acceptance is tracked in T005.
- The registered `commission-policy` qualification passed 13 checks with
  Chrome and pinned local Postman. The collection passed 8 requests and 29
  assertions. The CI shard selects and provisions Postman for this journey.
