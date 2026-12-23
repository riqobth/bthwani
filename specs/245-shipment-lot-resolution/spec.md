# Resolve shipments by recorded lot

A Store owner can select the actual recorded lot when receiving, returning or
recording loss for part of a shipment. Show the remaining lot quantities and
expiry dates in the shipment workspace. Where stock is untracked, identify that
quantity explicitly. A resolution affects only the selected allocation.

The current shipment writer selects lots automatically in expiry order. That
can assign a partial receipt or loss to a different physical lot. Preserve
historical events and exact retries. Require an explicit allocation when more
than one recorded lot or a mixture of tracked and untracked stock remains.
A single unambiguous allocation may retain the existing request shape.

Inventory serializes resolutions on the shipment and rejects stale quantities.
Receipts and returns preserve lot identity at the destination. Loss removes
only the selected in-transit quantity. Retain the selection in event history.
Untracked quantities never acquire an invented lot identity.

Reference context is Fleetbase Pallet `d1b07c89564fca3616e258a9166c5d008cf1a851`,
`server/src/Models/StockTransfer.php`. Use BTHWANI's existing shipment events,
lot balances and scoped owner access. No reference code is imported.
