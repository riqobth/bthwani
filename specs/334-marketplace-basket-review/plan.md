# Plan

## Reference decision

Fleetbase Storefront at `1b6c0b07a850e8253ec6609632b9af8165a0c3f5`,
`server/src/Models/Product.php`, `server/src/Models/Cart.php` and
`server/src/Support/OrderPayments.php` separates product identity and checkout
amounts. It does not establish cross-Store basket equivalence. Retain BTHWANI's
public catalogue projection and consent boundary. No reference code is imported.

## Design review

The prior complete-only comparison hides partial matches and source items
without identifiers. A new read model returns explicit line outcomes, using
the public catalogue projection for every offered price. Ambiguous identities
are never resolved automatically. The old route adapts the same owner result
to its original complete-only contract. Cursor advancement follows public
matching Stores, so private offers cannot influence visible results.

## Verification

Exercise SQL consent and visibility, source and target ambiguity, missing and
insufficient offers, unit/currency mismatches, exact totals and pagination.
Verify client validation and the real Customer comparison, including failure
and recovery. Keep delivery and discounts outside the merchandise total.

## Basket item detail refinement

For a successfully reviewed Store basket, show up to three item lines with
quantity, sale unit, unit price and line total. Expand to inspect the remaining
lines. Changed or unavailable baskets do not display the previous amounts as
verified. The existing Store checkout remains the commitment boundary.
