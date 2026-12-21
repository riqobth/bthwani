# Plan

Keep total stock and reservations with Inventory. Record lot breakdowns within the same transactions as their existing effects. Track shipment allocations until arrival, return or loss. Reject total-only counts below recorded lot balances until the Merchant records the relevant reductions. Use the existing scoped Merchant workspace and persistent request recovery.

Inventory provides an owner-scoped, read-only order review of expired held lots. The Merchant requests it for the selected order on demand. Recheck after an order refresh. Keep fulfillment and financial decisions with their existing owners.
