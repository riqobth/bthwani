-- +goose Up
ALTER TABLE ONLY finance.synthetic_topups
    ADD CONSTRAINT synthetic_topups_entry_id_key UNIQUE (entry_id);

ALTER TABLE ONLY finance.synthetic_topups
    ADD CONSTRAINT synthetic_topups_pkey PRIMARY KEY (provider, transfer_ref);

ALTER TABLE ONLY finance.synthetic_wallet_bindings
    ADD CONSTRAINT synthetic_wallet_bindings_pkey PRIMARY KEY (provider, wallet_ref);

ALTER TABLE ONLY finance.synthetic_wallet_versions
    ADD CONSTRAINT synthetic_wallet_versions_pkey PRIMARY KEY (role, person_id, provider, version);

ALTER TABLE ONLY finance.synthetic_wallet_versions
    ADD CONSTRAINT synthetic_wallet_versions_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY finance.synthetic_wallet_change_decisions
    ADD CONSTRAINT synthetic_wallet_change_decisions_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY finance.synthetic_wallet_change_decisions
    ADD CONSTRAINT synthetic_wallet_change_decisions_proof_id_key UNIQUE (proof_id);

ALTER TABLE ONLY finance.synthetic_wallet_change_requests
    ADD CONSTRAINT synthetic_wallet_change_requests_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY finance.synthetic_wallet_reviewers
    ADD CONSTRAINT synthetic_wallet_reviewers_pkey PRIMARY KEY (person_id);
