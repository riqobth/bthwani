# Move available stock to and from a Store branch

Owner: [Catalogue and Inventory #24](https://github.com/riqobth/bthwani/issues/24).

Merchants can record a completed physical movement of an exact quantity of an
existing Stock from its unlocated pool to one Store branch, or return it. This
is not a new supply receipt, a reservation move, an in-transit workflow or a
branch-backed checkout. Existing checkout continues to draw only from the
unlocated balance. No location is inferred for existing stock or orders.

- Authorization is current and Stock, Offer, Store and branch must agree.
- Both sides change once in one transaction and have linked movement entries.
  No movement of a held quantity, negative balance, overflow or second writer.
- Replay of the exact identity returns the original result without another
  transfer. A changed intent under the same identity or a stale view fails.
- A disabled branch can send stock back, but cannot receive it. No unit or
  physical address relabeling that would reinterpret existing located stock.
- The Merchant can read both balances and the most recent transfer result
  without mistaking them for products available for branch checkout.
