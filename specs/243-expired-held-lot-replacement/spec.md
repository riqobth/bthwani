# Replace expired held lots

Inventory (#24) lets a Store owner replace recorded expired lots held for an
order with eligible recorded lots at the same location. Review the affected
lots in the order workspace, then explicitly confirm. Preserve the order
quantity, price, payment and untracked allocation. No automatic cancellation.

Only pending, accepted or ready orders without a committed delivery can be changed. An unclaimed offer may remain open.
Lock the order and stock in the existing order, reject insufficient tracked
replacement stock and retain an immutable before/after receipt. A retry with
the original revision returns the outcome while that revision remains current. Expiry uses the Aden date.

Prevent preparing or handing over an order with expired recorded holds. Once
custody has transferred, completion and settlement must remain possible.

Reference decision: Fleetbase Pallet `d1b07c89564fca3616e258a9166c5d008cf1a851`,
`server/src/Models/StockTransfer.php` describes stock transfers. BTHWANI's
existing location and lot allocation functions own this correction. No code is
imported. A transfer would change location and cannot replace an order hold.
Untracked stock has no expiry evidence and is never selected as replacement.
