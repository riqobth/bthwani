# Plan — Merchant Captain selection

The fulfillment domain owns targeting and reoffer authorization. Store order
readback distinguishes withdrawn offers through the scoped commerce view.
Customer and Captain projections retain their existing visibility.

The HTTP contract exposes the withdrawn status. The Merchant can select another
eligible Captain or request automatic distribution. The server rechecks current
eligibility and order revision for either command.

Verify the forward migration on historical and current schemas, scoped readback,
replay and the authenticated Merchant, Captain and Operator journeys.
