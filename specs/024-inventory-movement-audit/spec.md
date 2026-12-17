# Review older movements for one Stock

Owner: [Catalogue and Inventory #24](https://github.com/riqobth/bthwani/issues/24). This does not create a second inventory writer, implement warehouses or alter any reservation.

A Merchant investigating a recount, reservation, release or consumption can see records older than the most recent 20 without downloading all movements. Show historical units and counts as recorded. If an older page temporarily fails, keep the last read in view and allow retry; never advance the cursor on a failed read.

## Acceptance

- The current stock snapshot retains its existing wire shape and newest 20 rows.
- Older pages contain up to 20 descending immutable movement IDs below the accepted cursor, without duplicates. Newer movements do not shift the continuation.
- Each cursor must belong to the same authoritative stock and each read must check current Store access. Unknown or unrelated cursors return no data.
- Chrome can traverse to the opening balance, recover from interruption, and return to the current list without a stock write. The page does not assert any physical warehouse count.

## Reservation history

The same Stock view must let a Merchant audit the obligations beyond the newest
20 reservations separately from movement history. Show the authoritative
current state of each historical obligation, not a history of state transitions.
Preserve the snapshot contract and scope each bounded continuation to the
current Store, Offer, canonical Stock and an existing reservation anchor.
With identical recording times, order identity breaks ties. Newer records must
not shift a continuation. A retry cannot write or silently clear the last
visible page; loss of read access no longer presents an outdated Stock snapshot.
