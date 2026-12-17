# Store and BTHWANI Captain delivery

[Fulfillment #55](https://github.com/riqobth/bthwani/issues/55) · [Plan](plan.md) · [Verification tasks](tasks.md)

## User scenarios

1. A Customer selects a Captain pool at checkout. After an interruption the [saved attempt](../052-customer-checkout-recovery/spec.md) shows that choice before retry. Customer Pickup has no pool.
2. A Captain eligible for both pools can distinguish the offer before accepting. A Captain without Store membership can accept a BTHWANI offer. A Store offer requires active affiliation with that Store.
3. A Merchant authorizes handover to the assigned Captain. The Captain confirms pickup and shows the proof to the Customer, who confirms receipt.

## Acceptance

- Expired offers and offers from suspended Merchants disappear. Concurrent claims produce one assignment. A Store membership revocation committed ahead of a waiting claim denies it.
- Before pickup, loss of required membership hides the task and blocks handover. The Merchant can reoffer it. After pickup, the active holder retains the task through receipt and reassignment is denied.
- An offer reveals only the coarse area and operational identifiers. The assigned Captain sees the destination. Proof is available only during custody and disappears at receipt.
- Delivery consumes the reservation exactly once. Receipt alone does not establish settlement or cash collection.
