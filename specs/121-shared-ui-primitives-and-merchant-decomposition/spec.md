# Shared UI primitives, Merchant workspace decomposition, and Operator overview skeletons

## Scope
- **Shared primitives in `@bthwani/ui-expo/components`**:
  - Add `'justifyContent'` to `LayoutProps`.
  - Export `Badge` (`neutral`, `accent`, `success`, `warning`, `danger`) backed by semantic theme tokens.
  - Export `Banner` (`info`, `success`, `warning`, `danger`) with default accessible `role` (`alert` for warning/danger, `status` for info/success).
  - Export `SkeletonCard` (`lines` defaulting to `3`) for loading states.
- **Primitive adoption across Customer & Merchant**:
  - Replace inline status/stock/cart badges in `MarketplaceResults.tsx`, `StoreExperience.tsx`, and `CatalogPanel.tsx` with `Badge`.
  - Replace inline `notice` and `error` surface cards in `MerchantWorkspace.tsx` with `Banner`.
- **Merchant workspace decomposition (`apps/merchant`)**:
  - Extract `StoreSettingsPanel.tsx` from `MerchantWorkspace.tsx` preserving `display: active ? 'flex' : 'none'` and accessibility hiding for inactive sub-tabs.
  - Extract `MerchantAccountModals.tsx` (`personalOpen`, `securityOpen`, `pendingSwitch`) from `MerchantWorkspace.tsx`.
- **Merchant catalog grid & orders nav badge (`apps/merchant`)**:
  - Render `CatalogPanel` offers in a responsive 2-column grid on wide screens (`width >= 960`), expanding active/edited/expanded cards to full width (`100%`).
  - Add optional `pendingOrderCount` visual pill to `WorkspaceNavigation` on the `orders` item, hidden from assistive technology so the `الطلبات` accessible name remains exact.
- **Operator overview skeletons (`apps/operator`)**:
  - Replace `'…'` metric placeholders and `'جارٍ التحميل…'` support-case placeholder in `OperationsOverview.tsx` with Ant Design `Skeleton.Input` and `Skeleton`.

## Acceptance
- `pnpm run check:fast` passes.
- `pnpm --filter @bthwani/operator run build:web` passes.
- Focused Playwright browser journeys pass against the running local `preview` environment:
  - `customer-browsing-browser.cjs`
  - `marketplace-browsing-browser.cjs`
  - `catalogue-browser.cjs`
  - `merchant-activity-browser.cjs`
  - `merchant-priority-browser.cjs`
  - `operator-navigation-browser.cjs`
  - `role-navigation-browser.cjs`
