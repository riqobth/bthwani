# Consistency analysis

The removed service workflow was independent of parcel quotes. Shared
Customer history, checkpoint and polling utilities remain in use by parcels
and rides. The original retirement migration preserved records and refused
outstanding accepted work. HTTP removal is a breaking change for older clients
of the retired endpoints.

## Review and evidence

The previous reference comparison and pinned paths are preserved in
[the original specification](../308-enterprise-service-requests/spec.md).
The owner chose retirement, so no external implementation was adopted.

The local security review traced the removed HTTP handlers, runtime database
grants and private records. The original migration refused accepted or in-progress
commitments. PostgreSQL qualification verified refusal, rollback, completion,
preservation and parcel quote access.
The Go route test verifies 404 for the retired endpoints. The canonical
OpenAPI comparison found no changes outside the 16 removed paths and 19
removed schemas.

The 100x coverage check found no existing ledger rule for the new SQL
migration or Go test. The native PostgreSQL migration qualification and Go
route tests provide the evidence for these files. No independent reviewer or
external code review service was used.

## Local data correction

The current development policy treats all local records as disposable. The
retirement migration no longer waits for synthetic accepted or in-progress
requests to be resolved. It still revokes runtime access to the retired
workflow and leaves parcel approval available. Retained records remain protected.
No production transition was performed.

The focused PostgreSQL check applied version 316, created both synthetic
states, applied version 317, checked privileges and completed the remaining
stream. The previous migration refused the synthetic request in an isolated
comparison. No independent reviewer was used.

The 100x transition check caught the reinstated blocker in one seeded
mutation. All 51 SQL bindings regenerated without differences.
`pnpm run check:live` passed six affected checks. The development profile was
reset, rebuilt through version 338 and passed eight runtime checks. The full
locked migration suite was not rerun after this correction.
