# Count recorded lots at a stock location

The Store owner counts physical units of a recorded lot at the central location
or a branch. The count includes held units still at that location. Inventory
keeps reservations unchanged and adjusts only the selected lot and the stock
aggregate. The owner can separately count untracked units without assigning
a lot identity. Show available and held quantities before confirmation.

Reject a count below the held quantity for that allocation. Reject stale
movement revisions, foreign lots and counts while a held order is in physical
delivery custody. Preserve original count receipts and exact retries. Aggregate
counts remain available for wholly untracked stock. Tracked stock requires
allocation-specific counts.

Count, reservation, release and physical pickup serialize on the stock row.
Record a movement even for a zero aggregate change when allocation changes.
Preserve existing historical data and distinguish historical aggregate counts.

BTHWANI v170 owns lot balances and v142/v143 own counts. Fleetbase Pallet
d1b07c89564fca3616e258a9166c5d008cf1a851,
server/src/Models/StockTransfer.php provides location context. No code imported.
