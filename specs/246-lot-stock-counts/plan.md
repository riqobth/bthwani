# Plan

Lock root before location and check active owner access. Read held allocations
from reservation lot evidence and derive untracked held units from the
remaining reservation quantity. Use a stock movement ID as the count basis.
Persist one immutable receipt per request and a movement for each accepted
allocation count. Fence old aggregate writes when tracked quantities exist.
Lock the same stock rows during delivery pickup and reject counts during custody.

Expose paginated allocation balances including held-only lots and an explicit
untracked balance. Integrate confirmation and persistent recovery in Merchant.
Verify permissions, stale counts, concurrent pickup and reservation, replay,
legacy counts, branch isolation and expired lots.

## Contracts and migration

Use migration 222 to add `inventory.lot_counts`, the owner command and
paginated read. Keep old count receipts and replay checks intact. Reject
aggregate count and catalogue stock edits for tracked balances after replay
and before mutation. Update the existing lot adjustment owner to write its
movement directly. Fence changes to held lot allocations with a zero-delta
movement. Lock stock before delivery pickup and reject counts during custody.

GET `/stores/{id}/items/{itemId}/stock/{stockId}/count-lots?after=` returns
stockId, unit, branchId, expectedMovement, blocked, untracked, lots and next.
Each lot has lotId, code, unit, expiresOn, available and held. Untracked has
available and held. Held values are decimal strings. Pages are ordered by lot ID.
POST to `/stores/{id}/items/{itemId}/stock/{stockId}/count-lots` accepts
requestId, expectedMovement, lotId (UUID or null), and physicalQty. The receipt
contains requestId, storeId, itemId, stockId, lotId, expectedMovement,
physicalQty, held, availableBefore, availableAfter and unit. Return 400 for
invalid input, 404 for inaccessible stock or lot, and 409 for a stale basis,
custody, insufficient physical quantity or changed request intent.

Modify the Inventory SQL owner, SQLC queries, Go inventory handlers, OpenAPI
and generated clients. Add the Merchant count panel and persistent command
slot using existing account-scoped storage. Keep existing untracked count
journeys. Verify the database fixture before the API, then run browser recovery,
concurrency and full migration qualification. Forward recovery preserves receipts.
