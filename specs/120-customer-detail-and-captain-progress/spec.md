# Customer quick-view detail, marketplace badges, and Captain mission progress

## Scope
- **Marketplace store cards (`apps/customer`)**: Display live status and fulfillment badges (`مفتوح للطلبات`, `استلام`, `توصيل`) and the number of items already in the customer's cart for each store (`في السلة (N)`).
- **Product detail quick-view modal (`apps/customer`)**: Allow opening an accessible `تفاصيل المنتج` modal from each `OfferCard` showing the large product image (or fallback icon), title, unit, price, stock quantity, pickup branch stock breakdown (resolved against `store.pickupLocations`), live quantity controls with distinct `aria-label` values, and dismissal via button, backdrop, or Escape key on Web.
- **Captain mission progress indicator (`apps/captain`)**: Show a glanceable 3-step progress bar (`إذن المتجر`, `استلام الطلب`, `تسليم للعميل`) on active missions (`assigned`, `authorized`, `picked_up`).

## Acceptance
- Opening and closing `تفاصيل صنف 50` works cleanly in `customer-browsing-browser.cjs` with no button-label collisions.
- `pnpm run check:fast` and focused Playwright journeys (`customer-browsing`, `marketplace-browsing`, `role-navigation`) pass against the running local `preview` environment.
