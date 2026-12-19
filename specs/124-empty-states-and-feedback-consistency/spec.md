# Empty state and feedback consistency across Customer and Merchant

## Scope
- Replace remaining plain-text loading, error, and empty-list states with the shared `@bthwani/ui-expo/components` primitives (`EmptyState`, `Banner`, `SkeletonCard`):
  - `apps/customer/src/features/discovery/FavoriteStores.tsx`: `Banner` for errors, `SkeletonCard` while loading, and `EmptyState` with a `heart` icon when empty.
  - `apps/customer/src/features/orders/CustomerOrders.tsx`: `EmptyState` with a `clipboard` icon and `role="status"` when `page.items.length === 0`.
  - `apps/merchant/src/features/orders/OrdersPanel.tsx`: `EmptyState` with a `clipboard` icon when `orders.length === 0`.
  - `apps/merchant/src/features/catalog/CatalogPanel.tsx`: `EmptyState` with `box`/`search` icons when `items.length === 0` or `filtered.length === 0` (including a `مسح البحث` quick action).

## Acceptance
- All existing accessible roles, labels, and text strings remain preserved.
- `pnpm run check:fast` passes.
- Focused Playwright journeys pass against the running local `preview` environment (`BTHWANI_BROWSER_CHANNEL=chrome`).
