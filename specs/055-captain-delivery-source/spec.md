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
- If the Captain account or task read is unavailable, hide the last known mission, destination and proof, and disable its actions. Show the temporary outage and automatically revalidate both before restoring any mission. A lost write response triggers readback, not a repeated command. If a write is rejected because the task has changed or is no longer available, the previous actions must not become available again during readback.
- A Merchant order read failure is not an empty Store. Hide stale order actions and keep a retry. On a lost or conflicting transition reply, re-read the authorized Store orders and availability without writing again; keep confirmed order state if a separate stock refresh fails.
- Delivery consumes the reservation exactly once. Receipt alone does not establish settlement or cash collection.

A Merchant explicitly confirms rejecting an order or replacing its assigned Captain. An authorized handover can be revoked only after the Store confirms it still holds the shipment, through the existing revision-checked transition. Opening, dismissing or refreshing a confirmation must not change reservations, money or dispatch state.

Customer handoff input accepts Arabic-Indic and Extended Arabic-Indic decimal digits and upper-case ASCII hex letters as presentation variants. The application sends the same canonical lowercase ASCII proof, with no change to length, expiry, authorization or acceptance of separators or hidden controls.

After confirming rejection, the Merchant reads current orders and affected stock if the write reply is lost, without replaying the command. If the stock read fails, the earlier quantity cannot be edited; retry reads only the Store catalogue while keeping available order state visible.

If the reoffer reply is lost and a fresh Store order read shows the task is offered, tell the Merchant it is awaiting a Captain. Do not replay the reassignment or show the destination to an unassigned Captain.

Display the server-provided availability and offer durations using elapsed
monotonic time. A device clock adjustment must neither hide a live offer nor
extend it; the server remains authoritative. Stop the one-second UI countdown
when availability ends without stopping the existing board refresh or hiding
an assigned task.
