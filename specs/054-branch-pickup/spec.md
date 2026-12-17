# Select a published Store pickup location

Owners: [Store operations #54](https://github.com/riqobth/bthwani/issues/54), [Commerce #52](https://github.com/riqobth/bthwani/issues/52) and [Fulfillment #55](https://github.com/riqobth/bthwani/issues/55).

A Store owner can make the address of one or more active branches available for pickup. Private branch addresses never become public by activation alone. A Customer can keep the original Store handover or explicitly choose an advertised branch. Withdrawing a branch or retiring its geography removes it from new checkout choices and never edits an earlier receipt.

## Acceptance
- Only explicit publication, active branch and geography, published Store and pickup capability expose a location in the opt-in Store read.
- Checkout pins the reviewed branch UUID and revision. A stale or wrong Store choice cannot reserve; the server snapshots the location and uses the existing stock writer.
- A pending selection that changes during refresh cannot silently fall back or submit. The same committed request replays after withdrawal; an exact receipt shows the historical address to the Customer and owner only.
- Previously committed orders and the original Store pickup flow remain unchanged. Choosing a branch is a pickup destination, not procurement, reservation from a warehouse, or allocation of stock to a location.
