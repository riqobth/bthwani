# Consistency and risk analysis

The legacy write accepted any active Operator and overwrote the mutable
preview setting without an attributable revision. The Finance operation now
requires a separate per-Store grant, locked during the transaction. Role or
grant revocation prevents further writes and receipt replay. Existing order
terms remain captured independently.

The Store row serializes revision checks and writes. A request identity lock
serializes cross-Store reuse, and an immutable receipt binds actor, Store,
expected revision and rate. The read permission is only a hint. A command
rechecks authority. A timeout can follow a committed write, so the client
retries the same identity and reads the current policy separately.

Existing rows receive revision one and no fabricated publication evidence.
Absent rows retain the synthetic fallback at revision zero. Actual rates,
approval, activation and grant provisioning remain protected owner decisions.

The fallback applies only to future order captures without an activated
agreement schedule for that Store and currency. The existing capture in
`00025_versioned_commission_terms.sql` selects the setting and agreement in
one statement snapshot. Scheduled terms take precedence and a gap in an
existing schedule fails closed. Already captured terms are immutable evidence.
Changing the fallback grants no commercial approval or activation.

The HTTP owner validates the external identity session for each request.
Finance then share-locks the current identity link and active Operator row,
locks the Store for publication, and share-locks the enabled Store grant
through the transaction. These locks serialize local revocation against the
publication or replay. A provider session revoked after authentication cannot
be atomically locked by the local database. Later requests authenticate again.
The request identity lock also serializes attempts to reuse one UUID across
Stores. Receipts bind the actor as well as the complete original input.
Both the legacy and versioned HTTP reads use the subject-bound Finance list.
The legacy response omits the new policy fields while retaining the same
transactional Operator check after HTTP authentication.

The migration preserves existing values and terms and removes the legacy
writer. Old binaries attempting that writer fail closed after migration.
Deploy the migration before the new binary and recover by rolling forward.
The down migration deliberately preserves evidence and does not restore the
unversioned writer. A code rollback may therefore leave policy editing
unavailable until the compatible binary is restored.

## Alternatives and reference decision

An Operator role check alone caused the defect. A global Finance flag would
allow publication across every Store, so the grant is scoped to the Store.
A mutable rate with a grant alone would still permit an old retry to overwrite
a newer publication. A revision and durable request receipt preserve both
intent and safe recovery. A second policy writer would introduce conflicting
authority, so the unversioned write is removed.

The existing BTHWANI Finance owner and captured terms remain authoritative.
The [Fleetbase Ledger invoice service at c1c79e1](https://github.com/fleetbase/ledger/blob/c1c79e1ae4bd7d4a8cd2eaf3abfa144e70e8c31a/server/src/Services/InvoiceService.php)
provides a transaction-bound invoice lifecycle. The inspected local
`platform/packages/ledger/server/src/Services/InvoiceService.php` matches its
vendored copy at SHA-256 `28997249e20ea2c381790c8a72e27e4e15e10b245af4a4548caad7de22ac28d3`,
as recorded in the [historical audit](../../docs/audits/REFERENCE-INVENTORY.ar.md#historical-product-audit).
Its invoice workflow does not establish the Store-scoped policy publisher
authority required here. Retain the BTHWANI SQL boundary and adapt the
transactional evidence principle. No reference code is imported.

## Remaining risks and verification

A lost response can follow a committed change. Replaying the same request
returns its original receipt and a fresh list shows current state. Revocation
can prevent replay. The Operator can explicitly archive the unresolved intent
without declaring the write failed, continue with other authorized Stores,
and restore the original command for later verification. The checkpoint is
bound to the verified account and Store. A Store grant is provisioned by the protected database owner,
with no automatic assignment. This synthetic preview does not approve real
terms or activate commercial agreements.

The real Chrome policy journey passed 6 harness checks in 21.17 seconds.
It exercised publication, a lost response and identical replay, delayed reads,
and another Store while the first Store's permission hint was revoked. The
permission hint was simulated for this browser case. PostgreSQL tests separately
exercise actual revocation. The browser verified archive, restore and replay.
The typed client and focused Operator checkpoint tests also passed.

The local Postman CLI 1.83.0 ran the saved
`postman/collections/commission-policy` requests against isolated HTTP,
PostgreSQL and identity services. Eight requests and 29 named assertions passed.
The collection covers scoped authority, denial, exact replay, conflicting
identity reuse, stale revisions and the legacy response shape. The runner
checks the requests against OpenAPI and disables report events.

An independent source review found the cross-Store recovery block and an
unscoped legacy read. Both were corrected and covered by the tests. The 100x
bounded checkpoint property caught 3 of 3 sampled mutations with seed 23.
The source review and local tests cover the changed scope. Existing unrelated
100x ledger entries still report stale or unproven evidence. CodeRabbit was
not sent unpublished source because external disclosure is not authorized.
The earlier 14-check HTTP probe was temporary and preceded the final legacy
read change. The saved Postman collection, browser and migration checks are
the reproducible evidence for the current candidate.

See the [specification](spec.md), [plan](plan.md) and [tasks](tasks.md) for
acceptance and measured evidence.
