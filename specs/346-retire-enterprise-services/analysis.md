# Consistency analysis

The removed service workflow was independent of parcel quotes. Shared
Customer history, checkpoint and polling utilities remain in use by parcels
and rides. Historical migrations remain unchanged. The new migration preserves
records and refuses to retire outstanding accepted work. HTTP removal is a
breaking change for older clients of the retired endpoints.

## Review and evidence

The previous reference comparison and pinned paths are preserved in
[the original specification](../308-enterprise-service-requests/spec.md).
The owner chose retirement, so no external implementation was adopted.

The local security review traced the removed HTTP handlers, runtime database
grants and private records. The migration refuses accepted or in-progress
commitments and leaves historical data intact. PostgreSQL qualification
verified refusal, rollback, completion, preservation and parcel quote access.
The Go route test verifies 404 for the retired endpoints. The canonical
OpenAPI comparison found no changes outside the 16 removed paths and 19
removed schemas.

The 100x coverage check found no existing ledger rule for the new SQL
migration or Go test. The native PostgreSQL migration qualification and Go
route tests provide the evidence for these files. No independent reviewer or
external code review service was used.
