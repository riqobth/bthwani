# Plan

## Detailed Implementation Plan

### Contract and database

- Modify `backend/contracts/http/openapi.json` to add the optional integer `orderId` query parameter, range 1 to 9007199254740991. Regenerate `backend/internal/transport/httpapi/api.gen.go` and `packages/api-client/src/generated/api.generated.ts` with the pinned tools.
- Add `backend/database/migrations/00173_operator_order_support.sql` for the order index and filtered Support function. Add `00174_operator_order_support_latest.sql` to use a per-case latest-message lookup. Record both in `infra/dev/migrations.sha256`. The actor gate and runtime execute grant remain with Support.
- Modify `backend/internal/modules/support/internal/queries/query.sql` and regenerate `query.sql.go` in the same directory. Use the existing general query when the filter is absent.

### Server and client

- Modify `backend/internal/modules/support/module.go` to reject invalid or repeated IDs and mismatched response rows. Preserve the existing state filter, descending latest-message cursor, and 51-row lookahead for 50-row pages. Invalid input returns 400, concealed actor denial returns 404, and invalid results return 503.
- Modify `packages/api-client/src/operations/support.ts` to accept the optional Operator-only filter. Add `support-order-scope.ts` and its test in the same directory. Reject invalid inputs and responses containing another order.
- Verify the server boundary in `backend/internal/modules/support/module_test.go` and client behavior in `packages/api-client/src/product-client.test.cjs`. Register the focused test in `infra/dev/client-tests.json`.

### Operator journey

- Add `apps/operator/src/features/orders/OrderSupportContext.tsx` and modify `OrderMonitor.tsx` in the same directory. Key the context by order ID to reset cursors on selection changes. Discard late responses after closing. Handle 401 through session recovery, 403 and concealed 404 as denied, and other failures with retry.
- Open `/support/{id}` through existing navigation. Case actions remain in `apps/operator/src/features/support/SupportPanel.tsx`.
- Verify navigation and read states in `tests/journeys/operator/order-monitor-browser.cjs`.

### Qualification

- Add `backend/database/tests/operator_order_support.sql` and extend `tools/locked-migrate/verify.py` to test upgrades through both migrations, actor denial, more than 50 cases and parity for all states and cursors.
- Extend `tests/journeys/merchant-store-access/qualification/verify_dev.py` with actual authorized and denied HTTP requests. Update `infra/dev/runtime_journeys.py` and its test to select Support for affected files.
- Run `pnpm run check:live`, the focused Support runtime journey, the Operator browser journey and the locked migration verifier. Record the bounded client predicate check in `verify/ledger.tsv` and its evidence files.

## Authorized case preview

Reuse the existing Support case read on expansion. Match both the case ID and order ID before showing the latest three public messages. Keep internal notes and all writes in the Support workspace. Verify a mismatched response and retry in the browser.
