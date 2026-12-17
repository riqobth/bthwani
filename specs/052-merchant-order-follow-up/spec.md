# Merchant order follow-up

Owners: [Commerce #52](https://github.com/riqobth/bthwani/issues/52) and
[role-scoped support #59](https://github.com/riqobth/bthwani/issues/59).

On the existing Store orders board, surface completed orders with an
unacknowledged post-delivery report or a physically received line awaiting
inspection. Each order appears once, newest first, max 20 and continuation
uses the existing ID boundary. Acknowledged reports without physical intake
do not imply that items are waiting for inspection. This is not a parallel
support inbox, authorization to refund/restock, or evidence of external
payment. Customer and legacy list contracts do not change.

An exact Order-number lookup opens an owned order without searching through
archive pages. It accepts Arabic and Persian digits and never distinguishes a
foreign order from an absent one. Returning restores the previous filter and
page boundary. Only the existing scoped actions are offered.
