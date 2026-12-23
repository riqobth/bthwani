# Draft coupon impact preview

## Scope
Merchant evaluates a new coupon against a synthetic subtotal and currency before creating it. The Promotions owner applies the same eligibility and integer discount calculation used for checkout. A preview never creates a coupon, reserves usage, or changes an order. Existing single-coupon, merchant-funded policy remains in force.

## Acceptance
- Only the current Store owner can evaluate its draft. An existing code conflicts with a new draft.
- Validate the same terms as creation, including schedule, currency and limits. Evaluate current eligibility and exact amounts without writes.
- Show funding, discount, final subtotal and ineligibility in the Merchant form. Changing the synthetic inputs clears stale results.
- Verify permission denial, invalid terms, duplicate codes, time windows, currency, minimum, numeric boundaries and equivalence with the published coupon. Checkout revalidates and cancellation restores usage through the existing owner.
