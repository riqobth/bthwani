# Consistency analysis

The pay endpoint promises a held payment. The current SQL returns an
existing hold before checking the order or release/settlement evidence.
The order lock already serializes hold, cancellation and settlement.
No new ledger entries, API shapes or payment providers are required.

The pinned Fleetbase Storefront reference
`1b6c0b07a850e8253ec6609632b9af8165a0c3f5` provides
`server/src/Support/OrderPayments.php`. Its summary accounts for subsequent
adjustments instead of relying on the original capture alone. Retain the
existing BTHWANI ledger and derive the decision from its immutable release
and settlement entries under the order lock. No Fleetbase code is imported.
Replacing the ledger for this decision would add migration and recovery risk
without improving the existing transaction boundary.
