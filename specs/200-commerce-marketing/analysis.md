# Consistency and risks

A campaign references a coupon in the same Store. Pausing a campaign removes its placement and leaves existing coupon commitments intact. Featuring requires current merchant consent. Results count all completed orders using the coupon, including direct code entry, and do not claim causal attribution. No customer lists, paid messages or platform-funded discounts are introduced. Review tenant isolation, concurrent consent changes, expired coupons and uncertain writes. Independent Goldfish review is unavailable under the current delegation constraint.

The implementation uses a unique coupon per campaign and shares the revision between Store and Operator changes. A stale Store update reloads the current state after a conflict. Platform featuring requires explicit Store consent and is removed when consent is withdrawn. Public reads also check the coupon and Store publication state.

Direct engineering review covered ownership, privacy, concurrency and unknown writes. Independent Goldfish review was unavailable under the delegation constraint. PostgreSQL migration qualification passed 350 checks, including the new campaign fixture. Go promotion and API composition tests, the OpenAPI validator, three application type checks and 206 client checks passed. The live Chrome journey verified creation, Operator featuring, customer discovery, stale revision recovery and pausing. Native device verification was unavailable. Platform-funded campaigns and marketing messages remain outside this increment.

Fleetbase Storefront e7e6c706c73a (server/src/Promotions/PromotionEngine.php)
keeps eligibility at checkout. Sharing needs no new promotion writer.
Shopify Dawn snippets/share-button.liquid informed the copy fallback only.
No tracking, payout, customer list or external redirect service is required.
