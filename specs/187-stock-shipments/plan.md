# Stock shipment plan

Inventory owns shipments and immutable command receipts. Dispatch and arrival use the existing stock movement authority with a shipment event link. Shipment row locks serialize partial resolution. The existing immediate transfer remains available for stock already moved physically.
