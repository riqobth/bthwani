# Store performance

The Merchant overview shows a read-only performance summary for one authorized Store over a rolling 7-day or 30-day period. All figures use orders created in the half-open interval `[from, until)` and never expose customer identities, order IDs or other Stores.

Definitions are explicit and reproducible:

- Status counts group every order created in the period by its current status: `pending`, `accepted`, `ready`, `completed`, `cancelled` or `rejected`.
- Completed sales group `completed` orders created in the period by their recorded currency. Each row reports the order count and the sum of merchandise `total_minor` values; it excludes delivery fees, settlement, refunds, reversals and returns.
- Top items list at most five item title/unit snapshots from `completed` orders created in the period, ranked by the number of completed orders containing each snapshot, then item ID, title and unit. Quantities are gross ordered quantities before returns.

An active Store owner with a non-revoked Store grant has the same read access as Store order reads. Delegated staff capabilities remain separately scoped. Missing or invalid periods are rejected. These figures are not settlement, payout, revenue recognition or conversion metrics.

The open Merchant overview rechecks performance every 30 seconds after a read completes. A failed refresh clears the prior figures. Backgrounding clears the snapshot and foregrounding reauthorizes it. An obsolete response cannot replace a newer period or Store.

The status section opens the existing authorized order board for pending,
active, past or all orders. These lists include all dates, as indicated in the
overview. The status counts remain restricted to the selected period.
