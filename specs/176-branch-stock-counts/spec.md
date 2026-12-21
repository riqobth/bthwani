# Branch stock counts

Issue [#24](https://github.com/riqobth/bthwani/issues/24)

A Merchant can count existing stock at a branch from the location balances. Counts include held reservations at that branch and leave unlocated stock and other branches unchanged. The inventory owner verifies the Store, branch, stock and movement revision under locks shared with transfers and checkout.

A repeated request returns the original receipt. A stale count or a count below held quantity is rejected. The Merchant can recover an uncertain result after reloading by selecting the same branch.

A branch without a stock identity needs an initial transfer before counting. Receiving, lots and expiry remain open.
