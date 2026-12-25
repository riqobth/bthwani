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

## Foreground recovery

- [x] Bind in-memory drafts and selected cases to the verified person and session.
- [x] Reauthorize the selected case or order before revealing its draft.
- [x] Clear denied drafts and preserve the original identity of an interrupted write.
- [x] Verify delayed and denied reads, interrupted writes and durable replay in authenticated Chrome.
- [ ] Verify native background and foreground interaction on authorized Android/iOS devices.

The isolated support journey passed 47 API checks and authenticated Customer
and Operator Chrome checks in 43.32 seconds. Chrome verified both case and
order draft recovery, denial clearing, and replay of an interrupted reply after
resolution without duplication. The harness removed its containers and three
anonymous volumes. Customer typecheck passed. Native lifecycle interaction
remains unverified.

## Response boundaries

- [x] Validate support write receipts against the submitted intent and reject private fields.
- [x] Verify focused Go tests and 47 isolated HTTP journey checks in 16.56 seconds.
