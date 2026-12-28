-- +goose Up
ALTER TABLE ONLY commerce.after_delivery_reviews
    ADD CONSTRAINT after_delivery_reviews_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY commerce.cash_order_confirmations
    ADD CONSTRAINT cash_order_confirmations_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY commerce.checkout_attempts
    ADD CONSTRAINT checkout_attempts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY commerce.checkout_journeys
    ADD CONSTRAINT checkout_journeys_id_customer_person_id_key UNIQUE (id, customer_person_id);

ALTER TABLE ONLY commerce.checkout_journeys
    ADD CONSTRAINT checkout_journeys_pkey PRIMARY KEY (id);

ALTER TABLE ONLY commerce.measured_return_receipts
    ADD CONSTRAINT measured_return_receipts_pkey PRIMARY KEY (order_id, item_id);

ALTER TABLE ONLY commerce.order_items
    ADD CONSTRAINT order_items_pkey PRIMARY KEY (order_id, item_id);

ALTER TABLE ONLY commerce.order_measured_quantities
    ADD CONSTRAINT order_measured_quantities_pkey PRIMARY KEY (order_id, item_id);

ALTER TABLE ONLY commerce.order_message_audio
    ADD CONSTRAINT order_message_audio_pkey PRIMARY KEY (message_id);

ALTER TABLE ONLY commerce.order_message_documents
    ADD CONSTRAINT order_message_documents_pkey PRIMARY KEY (message_id);

ALTER TABLE ONLY commerce.order_message_reads
    ADD CONSTRAINT order_message_reads_pkey PRIMARY KEY (order_id, reader_id, reader_role);

ALTER TABLE ONLY commerce.order_messages
    ADD CONSTRAINT order_messages_order_id_sender_id_sender_role_request_id_key UNIQUE (order_id, sender_id, sender_role, request_id);

ALTER TABLE ONLY commerce.order_messages
    ADD CONSTRAINT order_messages_pkey PRIMARY KEY (id);

ALTER TABLE ONLY commerce.order_pack_measurements
    ADD CONSTRAINT order_pack_measurements_pkey PRIMARY KEY (order_id, item_id);

ALTER TABLE ONLY commerce.order_pickup_locations
    ADD CONSTRAINT order_pickup_locations_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY commerce.order_saved_addresses
    ADD CONSTRAINT order_saved_addresses_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY commerce.orders
    ADD CONSTRAINT orders_pkey PRIMARY KEY (id);

ALTER TABLE ONLY commerce.orders
    ADD CONSTRAINT orders_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY commerce.return_inspections
    ADD CONSTRAINT return_inspections_pkey PRIMARY KEY (order_id, item_id);

CREATE INDEX after_delivery_pending_orders_idx ON commerce.after_delivery_reviews USING btree (order_id) WHERE (acknowledged_at IS NULL);

CREATE UNIQUE INDEX checkout_attempt_one_active_per_store ON commerce.checkout_attempts USING btree (customer_person_id, ((reviewed_body ->> 'storeId'::text))) WHERE (NOT closed);

CREATE INDEX checkout_attempts_journey ON commerce.checkout_attempts USING btree (journey_id) WHERE (journey_id IS NOT NULL);

CREATE INDEX checkout_journeys_owner_latest ON commerce.checkout_journeys USING btree (customer_person_id, created_at DESC, id DESC);

CREATE INDEX operator_orders_status_id_idx ON commerce.orders USING btree (status, id DESC);

CREATE INDEX order_messages_page_idx ON commerce.order_messages USING btree (order_id, id DESC);

CREATE INDEX orders_completed_marketing_customer_idx ON commerce.orders USING btree (customer_person_id, store_id, created_at, id) WHERE (status = 'completed'::text);

CREATE INDEX orders_completed_marketing_period_idx ON commerce.orders USING btree (created_at, store_id, id) WHERE (status = 'completed'::text);

CREATE INDEX orders_customer_idx ON commerce.orders USING btree (customer_person_id, id);

CREATE INDEX orders_store_idx ON commerce.orders USING btree (store_id, id);

CREATE INDEX return_inspection_pending_orders_idx ON commerce.return_inspections USING btree (order_id) WHERE (inspected_at IS NULL);

CREATE INDEX return_inspections_review_order ON commerce.return_inspections USING btree (inspected_at DESC, order_id DESC, item_id DESC) WHERE (inspected_at IS NOT NULL);
