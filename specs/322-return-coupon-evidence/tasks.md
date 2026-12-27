# Tasks

- [x] T1 Extend the Finance snapshot and explicit review boundary.
- [x] T2 Add the negotiated read contract, generated clients and validation.
- [x] T3 Display captured terms and lines, and prevent partial coupon refund
  routing in both UI and Finance.
- [x] T4 Verify migration, legacy replay, malformed evidence and concurrency
  using isolated PostgreSQL and focused Go and client tests.
- [x] T5 Complete integrated Operator browser and full locked migration
  qualification on the final candidate.

## Evidence

`python3 -B tools/locked-migrate/verify-merchant-coupon-refund.py` passed in
22.79 seconds, including the expanded projection fixture, historical refund
upgrade and concurrent posting checks. An earlier run passed in 24.23 seconds.

`go test ./internal/modules/finance/...` passed. The focused shared client
run passed 251 tests, including multi-line, zero and full discounts, malformed
or foreign evidence and legacy projection rejection. Browser and full locked
migration results remain pending.

Spec Kit 1.5.1 initialized successfully in an isolated temporary workspace.
The project specifications retain the existing governance and decisions.

The bounded 100x SQL property caught 9 of 9 planted defects, with zero
survivors or invalid edits. The property and result are recorded in
`verify/red/return-coupon-evidence.txt`,
`verify/mutation/return-coupon-evidence.txt` and
`tools/locked-migrate/return_coupon_evidence_mutations.json`.

The inspected-refund Postman collection passed 11 requests and 44 named
assertions against the real API. Three new requests cover the negotiated
projection, rejection of legacy coupon attestation and exact explicit
attestation replay. The isolated coupon-inspected-refund browser qualification
passed 28 runtime checks on the rebuilt four-role Web candidate, including
Operator confirmation recovery and role readback. The full locked migration
qualification passed 681 checks. Owned containers and volumes were removed.

Malformed historical captured coupons fail the entire evidence page closed
with 503. Per-row conflict projection remains an availability improvement
requiring a separately specified legacy and action contract.
