# Shared EmptyState primitive and Operator Store Review deep link

## Scope
- **Shared `EmptyState` primitive (`@bthwani/ui-expo/components`)**:
  - Export `EmptyState` with optional `icon`, `title`, `description`, `action`, `role`, and `align` (`start` | `center`).
  - Adopt `EmptyState` in Captain `CaptainScreen.tsx` and `MissionHistory.tsx`, and in Customer `MarketplaceResults.tsx`.
  - Adopt `Banner` (`tone="warning"`, `role="status"`) for `directionsError` and `trackingError` in Captain `Mission.tsx`.
- **Operator URL-routed Store Review deep link (`#/stores/:id`)**:
  - Parse optional numeric `:id` segment from `/stores/:id` in `apps/operator/src/app/App.tsx` and support `navigate('stores', storeId)`.
  - Pass `storeReviewTarget` through `OperatorPanels.tsx` to `StoreReviewQueue.tsx` as `initialStoreId` with `onClearStoreFilter`.
  - Filter `StoreReviewQueue` to the target store when `initialStoreId` is set and `query` is empty, showing a clear Ant Design info banner to reset to all submissions.
  - Deep-link the store row action button in `OperationsOverview.tsx` to `#/stores/:id`.

## Acceptance
- Navigating to `#/stores/:id` in Operator displays the `مراجعة المتاجر` queue filtered to that store ID with a reset action.
- `pnpm run check:fast`, `pnpm --filter @bthwani/operator run build:web`, and focused Playwright journeys pass against the running local `preview` environment (`BTHWANI_BROWSER_CHANNEL=chrome`).
