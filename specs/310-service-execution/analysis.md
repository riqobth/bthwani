# Consistency and risk analysis

## Review findings

The first fresh-context design review identified missing document binding,
atomicity, alternatives and operational limits. Migration 275 now selects
quoted documents by their recorded IDs and rejects inserts after acceptance.
The transaction writes the event and request together. The specification
records the alternatives, lock order, API deadline and retention limits.

The readiness review requested exact file boundaries, protocol details and
incremental verification. The plan records those decisions and the changed
files. A second review identified the legacy response compatibility risk.
Installed clients validate exactly 18 fields. The API now defaults to that
projection and negotiates execution fields with the explicit version header.
Legacy clients continue to see the accepted commitment.

A separate code review found a cross-tab checkpoint deadlock and a late
response that could replace a later selection. Identical saved commands can
now be retried independently. Navigation revisions protect the active view.
The execution input bound in OpenAPI leaves room for the next safe revision.

## Evidence

- The full locked migration verifier passed 578 checks in 379.58 seconds,
  including migration 275 and its SQL fixture. The fixture verifies
  authorization, immutable snapshots, rollback, expired accepted quotes and
  replay. The previous migration fixture also passed on the new schema.
- The focused enterprise journey passed 43 checks in 71.61 seconds with
  PostgreSQL, Go, Postman and Chrome. Postman passed 39 requests and 154
  assertions across 16 operations. Customer and Operator browser checks
  cover private reads, account switching, lost responses, navigation and
  scoped WCAG 2.2 AA scans.
- The TypeScript client suite passed 450 tests. The isolated 100x sample
  caught 16 of 20 mutations. The remaining four change an erased type, a
  fail-closed parse fallback, or the initial navigation counter without
  changing behavior.
- Customer and Operator Web builds passed. Focused Go tests and vet passed.
  The Go race detector was unavailable because this host lacks CGO and a C
  compiler. Database concurrency was exercised through real HTTP and SQL
  races.
- Physical-device interaction, live provider delivery and financial effects
  remain outside this slice. No production service was activated.

- The final live and fast checks passed after registering the concurrently
  prepared migration 276 in the working tree. The initial attempts failed on
  that unlisted migration. The staged lint check passed with 13 warnings and
  11 informational findings. The checkpoint contains only the 310 scope.
