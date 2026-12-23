# Tasks

- [x] Reserve settled Merchant funds against a captured approved wallet.
- [x] Implement Finance review and provider dispatch with durable reconciliation.
- [x] Integrate Merchant requests and Operator review and recovery.
- [x] Verify permissions, concurrent reservations, failure and ledger balance.
- [x] Qualify HTTP and browser journeys and record evidence at #23.

The locked migration run passed 447 checks in 293 seconds. The focused browser
run passed 32 checks in 37 seconds, including permission denial and recovery.
Postman passed 9 cases and 36 assertions. The branch fast check passed before
the final permission display correction, which passed focused lint and typecheck.
Provider operations are synthetic. Native device qualification and real provider
activation remain outside this increment.
