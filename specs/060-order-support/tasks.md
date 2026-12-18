# Acceptance

- [x] Verify ownership, active Operator grants, idempotency and terminal state.
- [x] Verify bounded lists and durable replies through the HTTP contract.
- [x] Exercise Customer and Operator journeys on local Web.
- [x] Verify activity ordering and exclusive inbox cursors.

The focused disposable HTTP qualification passed 25 checks. The locked
migration verifier passed 179 checks, including upgrades through 84 and
interruption recovery. Authenticated Chrome at a 390px viewport verified
creation, reply, lost-response retries, resolution and case lookup.
Customer Web export and Operator Vite build passed. The Operator build
reports a large chunk warning.
