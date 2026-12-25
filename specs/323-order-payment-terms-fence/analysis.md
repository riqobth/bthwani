# Consistency and risk analysis

## Current boundary

The Customer currently checks the order revision and amount before calling
the pay endpoint. The endpoint sends only a request ID.
[271](../../backend/database/migrations/00271_active_payment_hold_replay.sql)
locks the order and charges its current total. The request ID is not used to
bind the hold to an intent. Current checkout captures order lines and totals
before publication, and no supported price or quantity amendment was found.
The read/write race becomes a financial defect if those terms change.

## Transaction and compatibility

Use the original request ID as a unique Finance identity. Serialize it before
creating any posting, then lock the authorized order. Check any recorded
attempt against the exact original order, Customer and terms. A matching active
hold can replay after a later lifecycle revision. A new hold requires the
current revision, total and currency to match. Commit its attempt record and
balanced postings together. Check terminal journal evidence before returning
an active hold. Lock accounts in the existing order and recheck funds.

The legacy endpoint cannot prove reviewed terms. It may return a proven
active historical hold without creating a new effect. It receives a conflict
for a new hold. An old hold cannot be linked to a request ID that was never
stored. Existing receipts remain readable and exact fenced attempts survive
restart. A failed or absent read is not evidence of a rejected write.

## Boundaries

Cash, mixed tender, external payment, price amendments, refunds and
commercial terms remain outside this increment. Existing cancellation and
settlement paths must retain their locks and ledger invariants. Future
amendments must serialize with the hold and advance the order revision.
Roll forward with the compatible client and migration. Do not restore an
unfenced writer during rollback.

## Verification

- The isolated PostgreSQL 284-to-285 upgrade and concurrency checks passed.
  The full locked-migration run passed 608 checks in 455.55 s before the
  subsequent 286 locale-order correction.
- The exact-terms 100x mutation check caught 12 of 12 seeded defects. The
  Customer recovery check caught 19 of 19. These bounded checks do not cover
  every possible defect.
- The Customer Web recovery and HTTP run passed 44 checks in 37.78 s.
  Local Postman passed 7 cases and 28 assertions for the pay and attempt
  operations. Durable readback confirmed a single bound hold.
- Physical Android and iOS acceptance remains unverified. CodeRabbit was not
  sent unpublished source because private disclosure was not authorized.
