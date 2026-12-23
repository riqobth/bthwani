# Customer Store cart summary bar and remaining empty states

## Scope
- Show an accessible cart summary (`testID="store-cart-summary-bar"`) above the inline cart on narrow viewports when `review.lines.length > 0`. Count distinct lines and show the exact subtotal only for a valid review. Otherwise show a warning. The summary toggles visibility while preserving checkout form state.
- Replace remaining plain-text loading, error, and empty-list blocks with the shared `@bthwani/ui-expo/components` primitives (`EmptyState`, `Banner`, `SkeletonCard`) while preserving all existing Arabic text, `role="status"` / `role="alert"`, and action labels:
  - `apps/customer/src/features/addresses/AddressesPanel.tsx`
  - `apps/customer/src/features/support/CustomerSupportPage.tsx`
  - `apps/customer/src/features/stores/StoreReviews.tsx`
  - `apps/captain/src/features/delivery/MissionHistory.tsx`
  - `apps/merchant/src/features/stores/BranchesPanel.tsx`
  - `apps/merchant/src/features/captains/CaptainsPanel.tsx`

## Acceptance
- All existing accessible roles, labels, `testID` contracts, and text strings remain preserved.
- `pnpm run check:fast` passes.
- Focused Playwright browser checks pass against the local `preview` environment (`BTHWANI_BROWSER_CHANNEL=chrome`).

The inline cart works on native platforms without DOM scrolling. Wide screens retain the side panel.
