# Branch stock receiving

Issue [#24](https://github.com/riqobth/bthwani/issues/24)

A Merchant can record a delivery directly into an enabled Store branch. The inventory owner creates the branch stock identity when needed, records the delivery and its movement, and updates the associated offer revisions. Unlocated stock and other branches remain unchanged.

The receipt identifies both the catalogue stock and the actual location stock. The same request replays its original receipt, including after a branch is disabled. Duplicate delivery references at the same stock location are rejected. Merchant recovery is scoped to the Store, stock and branch.

Purchase orders, supplier accounting, lot and expiry tracking remain open.
