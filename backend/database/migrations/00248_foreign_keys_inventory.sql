-- +goose Up
ALTER TABLE ONLY inventory.branch_counts
    ADD CONSTRAINT branch_counts_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.branch_counts
    ADD CONSTRAINT branch_counts_expected_movement_fkey FOREIGN KEY (expected_movement) REFERENCES inventory.movements(id);

ALTER TABLE ONLY inventory.branch_counts
    ADD CONSTRAINT branch_counts_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY inventory.branch_counts
    ADD CONSTRAINT branch_counts_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.branch_counts
    ADD CONSTRAINT branch_counts_store_id_branch_id_fkey FOREIGN KEY (store_id, branch_id) REFERENCES merchants.store_branches(store_id, id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_branch_stock_id_fkey FOREIGN KEY (branch_stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_store_id_branch_id_fkey FOREIGN KEY (store_id, branch_id) REFERENCES merchants.store_branches(store_id, id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY inventory.bundle_assemblies
    ADD CONSTRAINT bundle_assemblies_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.bundle_assemblies
    ADD CONSTRAINT bundle_assemblies_output_item_id_store_id_fkey FOREIGN KEY (output_item_id, store_id) REFERENCES catalog.store_items(id, store_id);

ALTER TABLE ONLY inventory.bundle_assemblies
    ADD CONSTRAINT bundle_assemblies_recipe_id_store_id_fkey FOREIGN KEY (recipe_id, store_id) REFERENCES catalog.bundle_recipes(id, store_id);

ALTER TABLE ONLY inventory.central_counts
    ADD CONSTRAINT central_counts_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.central_counts
    ADD CONSTRAINT central_counts_expected_movement_fkey FOREIGN KEY (expected_movement) REFERENCES inventory.movements(id);

ALTER TABLE ONLY inventory.central_counts
    ADD CONSTRAINT central_counts_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY inventory.central_counts
    ADD CONSTRAINT central_counts_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.count_approvals
    ADD CONSTRAINT count_approvals_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.expired_hold_replacements
    ADD CONSTRAINT expired_hold_replacements_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.expired_hold_replacements
    ADD CONSTRAINT expired_hold_replacements_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY inventory.fixed_sale_packs
    ADD CONSTRAINT fixed_sale_packs_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.lot_counts
    ADD CONSTRAINT lot_counts_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.lot_counts
    ADD CONSTRAINT lot_counts_expected_movement_fkey FOREIGN KEY (expected_movement) REFERENCES inventory.movements(id);

ALTER TABLE ONLY inventory.lot_counts
    ADD CONSTRAINT lot_counts_lot_id_fkey FOREIGN KEY (lot_id) REFERENCES inventory.stock_lots(id);

ALTER TABLE ONLY inventory.lot_counts
    ADD CONSTRAINT lot_counts_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY inventory.lot_counts
    ADD CONSTRAINT lot_counts_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.measured_receipt_lots
    ADD CONSTRAINT measured_receipt_lots_receipt_id_fkey FOREIGN KEY (receipt_id) REFERENCES inventory.stock_receipts(request_id);

ALTER TABLE ONLY inventory.measured_receipt_lots
    ADD CONSTRAINT measured_receipt_lots_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.movements
    ADD CONSTRAINT movements_assembly_id_fkey FOREIGN KEY (assembly_id) REFERENCES inventory.bundle_assemblies(request_id);

ALTER TABLE ONLY inventory.movements
    ADD CONSTRAINT movements_order_id_stock_id_fkey FOREIGN KEY (order_id, stock_id) REFERENCES inventory.reservations(order_id, stock_id);

ALTER TABLE ONLY inventory.movements
    ADD CONSTRAINT movements_receipt_id_fkey FOREIGN KEY (receipt_id) REFERENCES inventory.stock_receipts(request_id);

ALTER TABLE ONLY inventory.movements
    ADD CONSTRAINT movements_shipment_event_id_fkey FOREIGN KEY (shipment_event_id) REFERENCES inventory.stock_shipment_events(request_id);

ALTER TABLE ONLY inventory.movements
    ADD CONSTRAINT movements_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.movements
    ADD CONSTRAINT movements_transfer_id_fkey FOREIGN KEY (transfer_id) REFERENCES inventory.branch_transfers(request_id);

ALTER TABLE ONLY inventory.purchase_batch_lines
    ADD CONSTRAINT purchase_batch_lines_batch_id_fkey FOREIGN KEY (batch_id) REFERENCES inventory.purchase_batches(id);

ALTER TABLE ONLY inventory.purchase_batch_lines
    ADD CONSTRAINT purchase_batch_lines_order_id_fkey FOREIGN KEY (order_id) REFERENCES inventory.purchase_orders(id);

ALTER TABLE ONLY inventory.purchase_batches
    ADD CONSTRAINT purchase_batches_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.purchase_batches
    ADD CONSTRAINT purchase_batches_supplier_id_fkey FOREIGN KEY (supplier_id) REFERENCES inventory.suppliers(id);

ALTER TABLE ONLY inventory.purchase_delivery_rejections
    ADD CONSTRAINT purchase_delivery_rejections_order_id_fkey FOREIGN KEY (order_id) REFERENCES inventory.purchase_orders(id);

ALTER TABLE ONLY inventory.purchase_delivery_rejections
    ADD CONSTRAINT purchase_delivery_rejections_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.purchase_order_cancellations
    ADD CONSTRAINT purchase_order_cancellations_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.purchase_order_cancellations
    ADD CONSTRAINT purchase_order_cancellations_order_id_fkey FOREIGN KEY (order_id) REFERENCES inventory.purchase_orders(id);

ALTER TABLE ONLY inventory.purchase_order_receipts
    ADD CONSTRAINT purchase_order_receipts_order_id_fkey FOREIGN KEY (order_id) REFERENCES inventory.purchase_orders(id);

ALTER TABLE ONLY inventory.purchase_order_receipts
    ADD CONSTRAINT purchase_order_receipts_receipt_id_fkey FOREIGN KEY (receipt_id) REFERENCES inventory.stock_receipts(request_id);

ALTER TABLE ONLY inventory.purchase_orders
    ADD CONSTRAINT purchase_orders_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.purchase_orders
    ADD CONSTRAINT purchase_orders_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY inventory.purchase_orders
    ADD CONSTRAINT purchase_orders_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.purchase_orders
    ADD CONSTRAINT purchase_orders_supplier_id_fkey FOREIGN KEY (supplier_id) REFERENCES inventory.suppliers(id);

ALTER TABLE ONLY inventory.purchase_receipt_lots
    ADD CONSTRAINT purchase_receipt_lots_receipt_id_fkey FOREIGN KEY (receipt_id) REFERENCES inventory.purchase_order_receipts(receipt_id);

ALTER TABLE ONLY inventory.purchase_receipt_lots
    ADD CONSTRAINT purchase_receipt_lots_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.reservation_lot_allocations
    ADD CONSTRAINT reservation_lot_allocations_order_id_stock_id_fkey FOREIGN KEY (order_id, stock_id) REFERENCES inventory.reservations(order_id, stock_id);

ALTER TABLE ONLY inventory.reservations
    ADD CONSTRAINT reservations_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY inventory.reservations
    ADD CONSTRAINT reservations_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.shipment_lot_balances
    ADD CONSTRAINT shipment_lot_balances_lot_id_fkey FOREIGN KEY (lot_id) REFERENCES inventory.stock_lots(id);

ALTER TABLE ONLY inventory.shipment_lot_balances
    ADD CONSTRAINT shipment_lot_balances_shipment_id_fkey FOREIGN KEY (shipment_id) REFERENCES inventory.stock_shipments(id);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_branch_store_id_branch_id_fkey FOREIGN KEY (branch_store_id, branch_id) REFERENCES merchants.store_branches(store_id, id);

ALTER TABLE ONLY inventory.stock_lot_adjustments
    ADD CONSTRAINT stock_lot_adjustments_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.stock_lot_adjustments
    ADD CONSTRAINT stock_lot_adjustments_lot_id_fkey FOREIGN KEY (lot_id) REFERENCES inventory.stock_lots(id);

ALTER TABLE ONLY inventory.stock_lot_adjustments
    ADD CONSTRAINT stock_lot_adjustments_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.stock_lot_balances
    ADD CONSTRAINT stock_lot_balances_lot_id_fkey FOREIGN KEY (lot_id) REFERENCES inventory.stock_lots(id);

ALTER TABLE ONLY inventory.stock_lot_balances
    ADD CONSTRAINT stock_lot_balances_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.stock_lots
    ADD CONSTRAINT stock_lots_root_stock_id_fkey FOREIGN KEY (root_stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_parent_stock_id_sku_id_unit_fkey FOREIGN KEY (parent_stock_id, sku_id, unit) REFERENCES inventory.stock(id, sku_id, unit);

ALTER TABLE ONLY inventory.stock_receipts
    ADD CONSTRAINT stock_receipts_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.stock_receipts
    ADD CONSTRAINT stock_receipts_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY inventory.stock_receipts
    ADD CONSTRAINT stock_receipts_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.stock_shipment_events
    ADD CONSTRAINT stock_shipment_events_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.stock_shipment_events
    ADD CONSTRAINT stock_shipment_events_shipment_id_fkey FOREIGN KEY (shipment_id) REFERENCES inventory.stock_shipments(id);

ALTER TABLE ONLY inventory.stock_shipments
    ADD CONSTRAINT stock_shipments_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.stock_shipments
    ADD CONSTRAINT stock_shipments_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY inventory.stock_shipments
    ADD CONSTRAINT stock_shipments_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.stock_shipments
    ADD CONSTRAINT stock_shipments_store_id_branch_id_fkey FOREIGN KEY (store_id, branch_id) REFERENCES merchants.store_branches(store_id, id);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_sku_id_branch_store_id_fkey FOREIGN KEY (sku_id, branch_store_id) REFERENCES catalog.store_skus(id, store_id);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_sku_scope FOREIGN KEY (sku_id) REFERENCES catalog.store_skus(id);

ALTER TABLE ONLY inventory.suppliers
    ADD CONSTRAINT suppliers_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.variable_sale_units
    ADD CONSTRAINT variable_sale_units_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);
