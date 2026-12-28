-- +goose Up
ALTER TABLE ONLY finance.inspected_wallet_refunds
    ADD CONSTRAINT inspected_wallet_refunds_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY finance.inspected_wallet_refunds
    ADD CONSTRAINT inspected_wallet_refunds_refund_entry_id_key UNIQUE (refund_entry_id);

ALTER TABLE ONLY finance.inspected_wallet_refunds
    ADD CONSTRAINT inspected_wallet_refunds_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY finance.partial_inspected_wallet_refunds
    ADD CONSTRAINT partial_inspected_wallet_refunds_pkey PRIMARY KEY (order_id, item_id);

ALTER TABLE ONLY finance.partial_inspected_wallet_refunds
    ADD CONSTRAINT partial_inspected_wallet_refunds_refund_entry_id_key UNIQUE (refund_entry_id);

ALTER TABLE ONLY finance.partial_inspected_wallet_refunds
    ADD CONSTRAINT partial_inspected_wallet_refunds_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY finance.return_evidence_attestations
    ADD CONSTRAINT return_evidence_attestations_pkey PRIMARY KEY (order_id, item_id, evidence_version);

ALTER TABLE ONLY finance.synthetic_refund_approvers
    ADD CONSTRAINT synthetic_refund_approvers_pkey PRIMARY KEY (person_id);
