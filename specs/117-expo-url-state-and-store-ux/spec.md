# Captain URL-synced navigation, Merchant overview skeletons, and Customer offer UX

## Scope
- **Captain URL-synced navigation**: Derive `page` (`mission` | `history` | `account`) from Expo Router `useGlobalSearchParams` (`/?page=history`, `/?page=account`, `/` for `mission`) and memoize `setPage` and `load` with `useCallback` so reloads preserve the active section and polling does not restart unnecessarily on unrelated renders. Unknown `page` values fall back safely to `mission`.
- **Merchant overview order-list skeleton**: Use the shared `@bthwani/ui-expo/components` `Skeleton` primitive paired with `role="status"` loading text while recent orders load in `MerchantOverview`.
- **Customer Store offer badges & sort indicator**: Show compact semantic status badges on `OfferCard` (`نفد المخزون` when `stockQty === 0`, `الكمية محدودة` when `1 <= stockQty <= 3`, `في السلة` when `quantity > 0`), and show the active non-default sort label beside the `ترتيب المنتجات` disclosure button with a compact wrapped sort row.

## Acceptance
- Reloading Captain Web on `/?page=account` keeps the Account section selected (`aria-pressed="true"`), and returning to Mission clears the `page` query parameter.
- `pnpm run check:fast` and focused Playwright journeys (`role-navigation`, `customer-browsing`, `merchant-activity`) pass against the running local `preview` environment.
