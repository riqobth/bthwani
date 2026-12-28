-- +goose Up
ALTER TABLE ONLY inventory.branch_counts
    ADD CONSTRAINT branch_counts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_sequence_id_key UNIQUE (sequence_id);

ALTER TABLE ONLY inventory.bundle_assemblies
    ADD CONSTRAINT bundle_assemblies_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.central_counts
    ADD CONSTRAINT central_counts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.count_approvals
    ADD CONSTRAINT count_approvals_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.expired_hold_replacements
    ADD CONSTRAINT expired_hold_replacements_pkey PRIMARY KEY (order_id, expected_revision);

ALTER TABLE ONLY inventory.fixed_sale_packs
    ADD CONSTRAINT fixed_sale_packs_pkey PRIMARY KEY (stock_id);

ALTER TABLE ONLY inventory.lot_counts
    ADD CONSTRAINT lot_counts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.measured_receipt_lots
    ADD CONSTRAINT measured_receipt_lots_pkey PRIMARY KEY (receipt_id);

ALTER TABLE ONLY inventory.movements
    ADD CONSTRAINT movements_pkey PRIMARY KEY (id);

ALTER TABLE ONLY inventory.purchase_batch_lines
    ADD CONSTRAINT purchase_batch_lines_order_id_key UNIQUE (order_id);

ALTER TABLE ONLY inventory.purchase_batch_lines
    ADD CONSTRAINT purchase_batch_lines_pkey PRIMARY KEY (batch_id, order_id);

ALTER TABLE ONLY inventory.purchase_batches
    ADD CONSTRAINT purchase_batches_pkey PRIMARY KEY (id);

ALTER TABLE ONLY inventory.purchase_batches
    ADD CONSTRAINT purchase_batches_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY inventory.purchase_delivery_rejections
    ADD CONSTRAINT purchase_delivery_rejections_order_id_reference_key UNIQUE (order_id, reference);

ALTER TABLE ONLY inventory.purchase_delivery_rejections
    ADD CONSTRAINT purchase_delivery_rejections_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.purchase_order_cancellations
    ADD CONSTRAINT purchase_order_cancellations_order_id_key UNIQUE (order_id);

ALTER TABLE ONLY inventory.purchase_order_cancellations
    ADD CONSTRAINT purchase_order_cancellations_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.purchase_order_receipts
    ADD CONSTRAINT purchase_order_receipts_pkey PRIMARY KEY (receipt_id);

ALTER TABLE ONLY inventory.purchase_orders
    ADD CONSTRAINT purchase_orders_pkey PRIMARY KEY (id);

ALTER TABLE ONLY inventory.purchase_orders
    ADD CONSTRAINT purchase_orders_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY inventory.purchase_receipt_lots
    ADD CONSTRAINT purchase_receipt_lots_pkey PRIMARY KEY (receipt_id);

ALTER TABLE ONLY inventory.reservation_lot_allocations
    ADD CONSTRAINT reservation_lot_allocations_pkey PRIMARY KEY (order_id, stock_id);

ALTER TABLE ONLY inventory.reservations
    ADD CONSTRAINT reservations_pkey PRIMARY KEY (order_id, stock_id);

ALTER TABLE ONLY inventory.shipment_lot_balances
    ADD CONSTRAINT shipment_lot_balances_pkey PRIMARY KEY (shipment_id, lot_id);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_id_catalog_stock_id_key UNIQUE (id, catalog_stock_id);

ALTER TABLE ONLY inventory.stock_lot_adjustments
    ADD CONSTRAINT stock_lot_adjustments_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.stock_lot_balances
    ADD CONSTRAINT stock_lot_balances_id_key UNIQUE (id);

ALTER TABLE ONLY inventory.stock_lot_balances
    ADD CONSTRAINT stock_lot_balances_pkey PRIMARY KEY (stock_id, lot_id);

ALTER TABLE ONLY inventory.stock_lots
    ADD CONSTRAINT stock_lots_pkey PRIMARY KEY (id);

ALTER TABLE ONLY inventory.stock_lots
    ADD CONSTRAINT stock_lots_root_stock_id_code_unit_key UNIQUE (root_stock_id, code, unit);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_offer_basis UNIQUE (id, sku_id, unit);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_parent_stock_id_branch_id_key UNIQUE (parent_stock_id, branch_id);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_pkey PRIMARY KEY (id);

ALTER TABLE ONLY inventory.stock_receipts
    ADD CONSTRAINT stock_receipts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.stock_receipts
    ADD CONSTRAINT stock_receipts_stock_id_reference_key UNIQUE (stock_id, reference);

ALTER TABLE ONLY inventory.stock_shipment_events
    ADD CONSTRAINT stock_shipment_events_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.stock_shipments
    ADD CONSTRAINT stock_shipments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY inventory.stock_shipments
    ADD CONSTRAINT stock_shipments_stock_id_reference_key UNIQUE (stock_id, reference);

ALTER TABLE ONLY inventory.suppliers
    ADD CONSTRAINT suppliers_pkey PRIMARY KEY (id);

ALTER TABLE ONLY inventory.suppliers
    ADD CONSTRAINT suppliers_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY inventory.variable_sale_units
    ADD CONSTRAINT variable_sale_units_pkey PRIMARY KEY (stock_id);

CREATE INDEX branch_transfer_source_idx ON inventory.branch_transfers USING btree (stock_id, sequence_id DESC);

CREATE UNIQUE INDEX count_approvals_stock_basis ON inventory.count_approvals USING btree (((command ->> 'stock'::text)), (((command ->> 'expected'::text))::bigint) DESC);

CREATE INDEX inventory_movements_stock_idx ON inventory.movements USING btree (stock_id, id);

CREATE UNIQUE INDEX inventory_one_assembly_effect ON inventory.movements USING btree (assembly_id, stock_id) WHERE (assembly_id IS NOT NULL);

CREATE UNIQUE INDEX inventory_one_opening ON inventory.movements USING btree (stock_id) WHERE (kind = 'opening'::text);

CREATE UNIQUE INDEX inventory_one_order_effect ON inventory.movements USING btree (order_id, stock_id, kind) WHERE (order_id IS NOT NULL);

CREATE INDEX inventory_replenishment_movements ON inventory.movements USING btree (stock_id, kind, recorded_at) WHERE (kind = ANY (ARRAY['opening'::text, 'unit_recount'::text, 'consume'::text]));

CREATE INDEX inventory_replenishment_purchases ON inventory.purchase_orders USING btree (store_id, stock_id);

CREATE INDEX inventory_reservation_held_stock_idx ON inventory.reservations USING btree (stock_id) WHERE (state = 'held'::text);

CREATE INDEX inventory_reservations_recent_idx ON inventory.reservations USING btree (stock_id, recorded_at DESC, order_id DESC);

CREATE INDEX purchase_batches_store_page ON inventory.purchase_batches USING btree (store_id, created_at DESC, id DESC);

CREATE INDEX purchase_delivery_rejections_page ON inventory.purchase_delivery_rejections USING btree (order_id, recorded_at DESC, request_id DESC);

CREATE INDEX purchase_lot_store_code ON inventory.purchase_receipt_lots USING btree (store_id, lot_code, receipt_id);

CREATE INDEX purchase_order_receipts_order ON inventory.purchase_order_receipts USING btree (order_id);

CREATE INDEX purchase_orders_offer ON inventory.purchase_orders USING btree (store_id, offer_id, created_at DESC, id);

CREATE INDEX purchase_receipt_lots_identity ON inventory.purchase_receipt_lots USING btree (store_id, stock_id, lot_code);

CREATE UNIQUE INDEX stock_receipt_one_movement ON inventory.movements USING btree (receipt_id) WHERE (receipt_id IS NOT NULL);

CREATE INDEX stock_shipment_event_page ON inventory.stock_shipment_events USING btree (shipment_id, recorded_at DESC, request_id DESC);

CREATE UNIQUE INDEX stock_shipment_one_movement ON inventory.movements USING btree (shipment_event_id) WHERE (shipment_event_id IS NOT NULL);

CREATE INDEX stock_shipment_page ON inventory.stock_shipments USING btree (store_id, offer_id, created_at DESC, id DESC);

CREATE UNIQUE INDEX stock_transfer_one_movement_per_side ON inventory.movements USING btree (transfer_id, kind) WHERE (transfer_id IS NOT NULL);

CREATE UNIQUE INDEX stock_unlocated_sku ON inventory.stock USING btree (sku_id) WHERE (branch_id IS NULL);

CREATE UNIQUE INDEX supplier_store_name ON inventory.suppliers USING btree (store_id, lower(name));

CREATE INDEX supplier_store_page ON inventory.suppliers USING btree (store_id, id);
