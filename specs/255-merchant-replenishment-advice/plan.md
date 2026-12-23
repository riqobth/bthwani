# Plan

## Inventory and contracts

- Create `backend/database/migrations/00227_replenishment_advice.sql` for scoped evidence, indexes and purchase unit-period capture. Preserve the applied preview migration.
- Create `backend/database/migrations/00228_replenishment_unit_evidence.sql` to expose the unit epoch, `00229_reviewed_purchase_unit_guard.sql` to guard confirmation under the stock lock, and `00230_purchase_receipt_unit_guard.sql` to reject new receipts for prior epochs while preserving replay and cancellation.
- Update `infra/dev/migrations.sha256`, `backend/internal/modules/inventory/internal/queries/query.sql` and generated `query.sql.go`.
- Create `backend/internal/modules/inventory/replenishment.go` and modify `purchase_orders.go` in the same directory. Update `backend/contracts/http/openapi.json`, generated `backend/internal/transport/httpapi/api.gen.go` and `packages/api-client/src/generated/api.generated.ts`.
- Update `packages/api-client/src/contracts.ts`, `operations/inventory.ts`, `validation/stock.ts` and create `validation/replenishment.ts` under `packages/api-client/src`. Validate identity, integer bounds and reviewed input.

## Merchant journey

- Create `apps/merchant/src/features/inventory/replenishment.ts` for bounded integer calculation and `ReplenishmentPanel.tsx` for the read, editable assumptions and refreshed evidence.
- Update `PurchaseOrdersPanel.tsx`, `purchase-order-slot.ts` and `StockDetailPanel.tsx` in that directory. Carry the reviewed stock and epoch through durable recovery. Reset state when the offer changes, including shared stock.
- Update `apps/merchant/src/features/catalog/useMerchantCatalog.ts` to connect the scoped read.

## Verification

- Create `backend/database/tests/replenishment_advice.sql` and `tools/locked-migrate/replenishment_concurrency.py`. Update `tools/locked-migrate/verify.py`. Cover permissions, expiry, purchase progress, A to B to A, stale confirmation and receipt replay, cancellation and concurrent relabel.
- Create `tests/journeys/catalogue/replenishment.test.cjs`, `replenishment-browser.cjs` and `tests/journeys/contract/replenishment-evidence/`. Update `tests/journeys/merchant-store-access/qualification/verify_dev.py`, `infra/dev/runtime_journeys.py` and `infra/dev/test_runtime_journeys.py`. Verify HTTP scope, invalid input, exact calculations, stale evidence, reviewed confirmation and replay.
- Record 100x evidence in `verify/ledger.tsv`, `verify/history.tsv`, `verify/red/replenishment-estimate.txt` and `verify/mutation/replenishment-estimate.txt`. Run affected builds and record native interaction limitations.

## Reference

Fleetbase Pallet revision 4b2cb8c38454ea156955d5088e1aa4f93500e744,
paths `server/src/Models/PurchaseOrder.php`, `PurchaseOrderItem.php` and
`StockTransaction.php`. Purchase progress and stock transactions are separate
there. BTHWANI reuses its authoritative records and approval workflow.
The upstream expected delivery field is absent from BTHWANI. The Merchant
enters the expected quantity for the planning period. No upstream code is imported.
