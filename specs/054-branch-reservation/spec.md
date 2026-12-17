# Reserve the Stock at the selected pickup branch

Owners: [Inventory #24](https://github.com/riqobth/bthwani/issues/24),
[Checkout #52](https://github.com/riqobth/bthwani/issues/52), and
[Store eligibility #54](https://github.com/riqobth/bthwani/issues/54).

A new checkout naming a public pickup branch must reserve that branch's exact
Stock, never silently substitute unlocated or another branch's units. At the
original Store and for delivery the existing Stock remains authoritative.
Previously recorded orders, including older branch address selections funded
from the unlocated balance, keep their original reservation and replay.

- Show saleable quantities at currently eligible public branches; do not expose
  private branches or add balances across locations. Confirm only for a
  location able to supply all lines as reviewed. The server checks again.
- Resolve all lines to the chosen Stock, aggregate shared-Stock demand, and
  serialize concurrent checkout, transfer, cancellation and consumption.
- Record the original Stock per line. Release or consume at that same Stock
  even if a Merchant withdraws the branch or geography changes after checkout.
- Preserve scope, prices, address snapshot, finance and the legacy catalogue
  response, with fresh evidence for concurrent claims and lost-reply replay.
