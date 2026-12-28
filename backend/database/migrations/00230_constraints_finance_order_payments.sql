-- +goose Up
ALTER TABLE ONLY finance.order_payment_attempts
    ADD CONSTRAINT order_payment_attempts_hold_entry_id_key UNIQUE (hold_entry_id);

ALTER TABLE ONLY finance.order_payment_attempts
    ADD CONSTRAINT order_payment_attempts_order_id_key UNIQUE (order_id);

ALTER TABLE ONLY finance.order_payment_attempts
    ADD CONSTRAINT order_payment_attempts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY finance.order_tender_splits
    ADD CONSTRAINT order_tender_splits_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY finance.order_tenders
    ADD CONSTRAINT order_tenders_pkey PRIMARY KEY (order_id);
