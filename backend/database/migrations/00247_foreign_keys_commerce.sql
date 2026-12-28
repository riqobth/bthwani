-- +goose Up
ALTER TABLE ONLY commerce.after_delivery_reviews
    ADD CONSTRAINT after_delivery_reviews_acknowledged_by_fkey FOREIGN KEY (acknowledged_by) REFERENCES identity.people(id);

ALTER TABLE ONLY commerce.after_delivery_reviews
    ADD CONSTRAINT after_delivery_reviews_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY commerce.cash_order_confirmations
    ADD CONSTRAINT cash_order_confirmations_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY commerce.checkout_attempts
    ADD CONSTRAINT checkout_attempt_parent_owner FOREIGN KEY (journey_id, customer_person_id) REFERENCES commerce.checkout_journeys(id, customer_person_id);

ALTER TABLE ONLY commerce.checkout_attempts
    ADD CONSTRAINT checkout_attempts_customer_person_id_fkey FOREIGN KEY (customer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY commerce.checkout_journeys
    ADD CONSTRAINT checkout_journeys_customer_person_id_fkey FOREIGN KEY (customer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY commerce.measured_return_receipts
    ADD CONSTRAINT measured_return_receipts_order_id_item_id_fkey FOREIGN KEY (order_id, item_id) REFERENCES commerce.order_measured_quantities(order_id, item_id);

ALTER TABLE ONLY commerce.order_items
    ADD CONSTRAINT order_items_item_id_catalog_stock_id_fkey FOREIGN KEY (item_id, catalog_stock_id) REFERENCES catalog.store_items(id, stock_id);

ALTER TABLE ONLY commerce.order_items
    ADD CONSTRAINT order_items_item_id_fkey FOREIGN KEY (item_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY commerce.order_items
    ADD CONSTRAINT order_items_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY commerce.order_items
    ADD CONSTRAINT order_items_stock_id_catalog_stock_id_fkey FOREIGN KEY (stock_id, catalog_stock_id) REFERENCES inventory.stock(id, catalog_stock_id);

ALTER TABLE ONLY commerce.order_measured_quantities
    ADD CONSTRAINT order_measured_quantities_order_id_item_id_fkey FOREIGN KEY (order_id, item_id) REFERENCES commerce.order_items(order_id, item_id);

ALTER TABLE ONLY commerce.order_message_audio
    ADD CONSTRAINT order_message_audio_message_id_fkey FOREIGN KEY (message_id) REFERENCES commerce.order_messages(id);

ALTER TABLE ONLY commerce.order_message_documents
    ADD CONSTRAINT order_message_documents_message_id_fkey FOREIGN KEY (message_id) REFERENCES commerce.order_messages(id);

ALTER TABLE ONLY commerce.order_message_reads
    ADD CONSTRAINT order_message_reads_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY commerce.order_message_reads
    ADD CONSTRAINT order_message_reads_reader_id_fkey FOREIGN KEY (reader_id) REFERENCES identity.people(id);

ALTER TABLE ONLY commerce.order_message_reads
    ADD CONSTRAINT order_message_reads_through_id_fkey FOREIGN KEY (through_id) REFERENCES commerce.order_messages(id);

ALTER TABLE ONLY commerce.order_messages
    ADD CONSTRAINT order_messages_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY commerce.order_messages
    ADD CONSTRAINT order_messages_sender_id_fkey FOREIGN KEY (sender_id) REFERENCES identity.people(id);

ALTER TABLE ONLY commerce.order_pack_measurements
    ADD CONSTRAINT order_pack_measurements_order_id_item_id_fkey FOREIGN KEY (order_id, item_id) REFERENCES commerce.order_items(order_id, item_id);

ALTER TABLE ONLY commerce.order_pickup_locations
    ADD CONSTRAINT order_pickup_locations_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY commerce.order_saved_addresses
    ADD CONSTRAINT order_saved_addresses_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY commerce.orders
    ADD CONSTRAINT orders_customer_person_id_fkey FOREIGN KEY (customer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY commerce.orders
    ADD CONSTRAINT orders_delivery_service_area_id_fkey FOREIGN KEY (delivery_service_area_id) REFERENCES geography.service_areas(id);

ALTER TABLE ONLY commerce.orders
    ADD CONSTRAINT orders_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY commerce.return_inspections
    ADD CONSTRAINT return_inspections_inspected_by_fkey FOREIGN KEY (inspected_by) REFERENCES identity.people(id);

ALTER TABLE ONLY commerce.return_inspections
    ADD CONSTRAINT return_inspections_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.after_delivery_reviews(order_id);

ALTER TABLE ONLY commerce.return_inspections
    ADD CONSTRAINT return_inspections_order_id_item_id_fkey FOREIGN KEY (order_id, item_id) REFERENCES commerce.order_items(order_id, item_id);

ALTER TABLE ONLY commerce.return_inspections
    ADD CONSTRAINT return_inspections_received_by_fkey FOREIGN KEY (received_by) REFERENCES identity.people(id);
