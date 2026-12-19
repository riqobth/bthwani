# Customer Store coupon validation preview (#58, #29)

## Scope
- Add a read-only coupon preview component (`apps/customer/src/features/checkout/CouponPreview.tsx`) inside `CartReview.tsx` (rendered when the cart is valid, non-free, and single-currency).
- Calls the public `POST /public/stores/{id}/coupons/validate` endpoint via `api.validateStoreCoupon`.
- Displays valid discount math (`discountMinor`, `finalSubtotalMinor`) with an explicit read-only preview note (`معاينة فقط — لا يُخصم الكوبون تلقائيًا عند تأكيد الطلب بعد`) and `تمويل التاجر`.
- Maps every server rejection `reason` cleanly to Arabic user feedback and resets stale preview results whenever `store.id`, `subtotalMinor`, or `currency` changes.
- Does not alter existing checkout requests, pricing authority, or `StoreExperience` / `CartReview` invariants.

## Acceptance
- `pnpm run check:fast` passes.
- `role-navigation-browser.cjs` passes against the running local `preview` environment.
