# Customer checkout recovery

[Commerce #52](https://github.com/riqobth/bthwani/issues/52) · [Plan](plan.md) · [Verification tasks](tasks.md)

## User scenarios

1. A Customer reviews two Stores. One creates an order but the reply is lost. After reload, the Customer opens the saved attempt and recovers that order. The other Store remains pending until the Customer acts.
2. A Customer returns after more than one page of reviews. Opening a past review shows the recorded order and closed or pending attempts belonging to that review.
3. A Customer signs out during recovery. Another account cannot see the original basket or its saved attempts.

## Acceptance

- Reconcile by the original request ID before retrying. A recorded order causes zero additional order submissions. An absent receipt permits only the exact reviewed command after explicit confirmation.
- A failed attempt read prevents checkout while verified account data remains usable. A failed directory read leaves owned baskets reachable.
- Preserve quantities, reviewed prices, handover method and [delivery source](../055-captain-delivery-source/spec.md). Cancelling one order releases only its own reservation and applicable hold.
- Opening or paging through history does not submit an order. A closed attempt without a receipt remains distinct from a cancelled order.
- Saved-attempt recovery is available on Home, the matching Store and from the cart. It must not replace the chosen cart, favorites, Store browsing or delivery filters. If a selected attempt disappears, do not substitute a different one.

Customer and Merchant order readback must select each applicable order header and its saved item lines in the same database snapshot. List cost must not add a round trip for each extra order. Preserve existing HTTP shape and ordering, role and Store isolation, payment visibility, and the exact historical values.

Customer order history lets customers alternate between all orders, current work, and terminal history without another request or any change to order state. A failed history read is not an empty filter. Keep the choice during an ordinary refresh and return to all orders after sign-out.

A Customer can open an individual order receipt from their order history, refresh its stable link and view the recorded lines, total, handover and current payment status. The link is read-only, fetches only that order, displays no snapshot during an account-verification or order-read outage and reveals no details to another account. This is product readback, not proof of funds capture or a tax invoice.

After Commerce confirms the exact order, expose its receipt from checkout without disrupting an active multi-Store review. Do not expose a receipt for an unconfirmed reservation.

Continuing a pending sibling in a resumed review records the confirmed order
in that same review. Match the original journey, request and Store, and retain
the other outcomes. A matching Store in a different journey is insufficient.
