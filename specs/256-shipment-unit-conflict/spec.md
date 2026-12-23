# Shipment unit changes

A Merchant editing an offer cannot change its stock unit while a shipment
has outstanding quantities. Return the normal conflict response and leave
the offer and stock unchanged. The Merchant can resolve the shipment and
then retry the edit. Price-only changes remain available.

Inventory's existing stock trigger protects outstanding shipments. Catalogue
must recognize the same condition under its stock lock before changing the
offer. Preserve the trigger for other writers. A concurrent dispatch and
unit change serialize on the stock row.

Fleetbase Pallet's StockTransfer model at
`d1b07c89564fca3616e258a9166c5d008cf1a851`,
`server/src/Models/StockTransfer.php`, provides transfer context.
BTHWANI's existing shipment lifecycle and unit guard remain authoritative.
No upstream code is imported.
