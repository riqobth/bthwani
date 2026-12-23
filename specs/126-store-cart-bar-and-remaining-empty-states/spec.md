# Customer Store cart summary bar and remaining empty states

## Scope
- Add a compact, accessible cart summary bar (`testID="store-cart-summary-bar"`) near the top of the offers column on narrow viewports (`!wide`) in `apps/customer/src/features/stores/StoreExperience.tsx` when `review.lines.length > 0`, showing item count, reviewed subtotal (or a warning badge when `Object.keys(review.errors).length > 0`), and a `مراجعة السلة` button that scrolls smoothly to `cartPanel`.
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

## Current narrow-screen behavior

The cart review is placed immediately below the summary on narrow screens.
The summary toggles visibility while preserving the checkout form state.
This also works on native platforms where the former DOM scrolling method
was unavailable. Wide screens retain the side panel.

The summary counts distinct cart lines, including lines needing correction.
It displays a subtotal only when the complete cart review is valid, using
the reviewed exact total. Invalid quantities, mixed currencies and overflow
show the review warning.
