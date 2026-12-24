# Operator platform analytics and live support badges

## Scope
- Add a read-only, owner-backed platform analytics endpoint `GET /operator/analytics/summary?days=7|30` (authorized exclusively via `requireOperator`) in the `commerce` module (`#60`).
- Add a dedicated `#/analytics` (`التحليلات`) hub in `@bthwani/operator` with period switching (`آخر 7 أيام` / `آخر 30 يومًا`), manual refresh, loading skeletons, partial/error retry handling, and `401`/`403` session handling.
- Surface live open support case count badges in the Operator sidebar `دعم الطلبات` item and header bell button (`#29`).

## Metric Definitions
- **Window**: `[from, until)` where `until = statement_timestamp()` and `from = until - (days * 24h)` for `days ∈ {7, 30}`.
- **counts**: counts of `commerce.orders` created in `[from, until)` grouped by current status (`pending`, `accepted`, `ready`, `completed`, `cancelled`, `rejected`).
- **completedSales**: per-currency `{ currency, orderCount, totalMinor }` for `commerce.orders` with `status = 'completed'` created in `[from, until)`, ordered by `currency` (excludes delivery fees, settlement, and returns; noted explicitly in the UI).
- **topStores**: top 5 stores by completed order count in `[from, until)` (`storeId`, `storeName`, `completedOrders`, `currency`, `totalMinor`) joined with `merchants.stores`, ordered deterministically (`completed_orders DESC, total_minor DESC, store_id ASC, currency ASC`).
- **platform**: live snapshot counts (`publishedStores`, `pendingStores`, `activeCaptains`, `openSupportCases`, `unsettledOrders`) read directly from their authoritative tables/views (`merchants.stores`, `fulfillment.captains`, `support.cases`, `finance.operator_unsettled_orders`).

## Acceptance
- SQL test `backend/database/tests/operator_platform_analytics.sql` passes, including unsupported window rejection.
- `python3 -B tools/locked-migrate/verify.py` passes with migration `00107`.
- Go handler tests in `backend/internal/modules/commerce/` pass (including `401`/`403` denial and `400` on invalid `days`).
- `@bthwani/api-client` unit tests cover `7`/`30` days, invalid `days`, `401`/`403`, and malformed payload rejection.
- `pnpm run check:fast` and `pnpm --filter @bthwani/operator run build:web` pass.
- Focused Playwright check verifies `#/analytics` renders real data, switches `7`/`30` days, shows live support badges, and produces no console or page errors.

### Window and completion rate presentation

Show both timestamps in Asia/Aden time, including seconds, and identify the
exclusive end. The completion percentage divides currently completed orders
by all orders created in the window, including open, cancelled and rejected
orders. With no orders, show an unavailable percentage. This is a status
snapshot of a creation cohort and can change on refresh.

The platform counts describe the snapshot at `until`, regardless of the
selected creation window. Display its timestamp separately. Pending settlement,
Store review and open support counts link to their named operational sections.

### Aggregate consistency

The client rejects a response when completed sales counts disagree with the
completed cohort, or when duplicate Store/currency rows or ranked totals exceed
the corresponding currency's sales. A Store may appear in multiple currencies.

### Store order navigation

The action for a ranked Store opens the order monitor with the exact Store
and completed status selected. The monitor shows all periods and currencies.
Published Stores need not appear in the pending Store approval queue.

Reference review used Fleetbase Storefront
`6d9ab8f91d26e007c7773f99b560737dd6a476f3`,
`server/src/Http/Controllers/AnalyticsController.php`. It scopes order
analytics by Store. BTHWANI reuses its existing authorized order monitor and
validated Store and status filters for the action. No source was imported
from the AGPL-3.0 reference.

### Platform actions

Each live count opens its matching operational view. Published Stores include
direct-only publication and exclude pending reviews. The authorized directory
is read-only for publication decisions and links to the existing appearance
editor. Active Captains, open support cases and unsettled orders open their
corresponding filtered sections. Preserve unsent support drafts when navigating.
