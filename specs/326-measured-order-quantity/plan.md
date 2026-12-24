# Plan

1. Establish the typed stock identity and an authorized offer creator using
   the existing Catalogue and Inventory creation owner. Reuse existing stock,
   lot and movement records. Keep legacy offer data untyped.
2. Refactor the common Commerce order owner to accept a private typed request
   for the bounded pickup path. Keep the existing signature as a legacy
   wrapper that rejects typed variable stock. Use the same reservation,
   Finance term capture and order state transitions for both paths.
3. Add a dedicated public write boundary for a measured pickup with the
   reviewed offer revision, rate, currency and exact base amount. Validate
   branch selection and wallet terms with the same checks as existing checkout.
   Reject unsupported paths before any durable effect. Make replay independent
   of current offer terms.
4. Add scoped typed read projections and update all affected API and client
   consumers. Hide variable offers from legacy public projections. Prevent
   legacy edit operations from changing typed stock units. Qualify consent,
   recovery and order readback before enabling the new path.
5. Test SQL and concurrent transactions in isolation, then qualify integrated
   HTTP, browser and applicable native journeys. Record measured results and
   remaining work with the owning issues.

## Compatibility and recovery

Use an additive migration and immutable new evidence. No historical quantity,
stock identity, price, agreement or financial receipt is converted. Keep
existing SQL entry signatures and status codes. A measured order's legacy
line is a single priced lot, so existing financial totals remain meaningful.
Any consumer requiring physical quantities must read the new snapshot.
Protect inspection/refund operations that otherwise interpret a line's
quantity as a physical count. Reject measured orders at unsupported owners.

The only initial measured write is a wallet pickup without coupon. The new
path must not call a legacy order writer and then amend its reservation.
The old and new entry points share a single transaction and stock writer.
If the existing owner cannot safely be reused, stop before enabling offers.

## Reference decision

BTHWANI's fixed packs in 00237, exact price helper in 00254, captured pack
measurements in 00255, shared stock checkout in 00147 and lot allocation in
00170/00238 are the implementation foundation. Fleetbase Storefront at
`1b6c0b07a850e8253ec6609632b9af8165a0c3f5` was inspected in
`server/src/Models/Product.php`, `ProductInventory.php`,
`ProductVariant.php` and `Cart.php`. Its location stock and product/variant
separation support the existing ownership. Those sources do not establish
the exact base-unit price and immutable measured reservation contract
required here. No upstream code is imported. Fixed packs alone cannot
represent an arbitrary requested amount. An independent measured ledger
would duplicate stock obligations. The shared owner couples measured sales to existing reservation and lot transitions, so their consumers must be qualified. Adapt the existing owners instead.

## Risks and decisions

A legacy line quantity of one is one priced lot, and must never be used as
physical demand for a measured order. Audit fulfillment, cancellation,
inspection, financial readback and reporting before enabling the path.
A changed reviewed price or terms revision requires renewed consent. Physical stock movements do not change the terms revision. Fractional
minor units are rejected rather than rounded without an approved rule.
Existing scheduled terms and financial policies remain authoritative.
No commercial rates or real provider terms are introduced.
