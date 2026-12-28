-- +goose Up
ALTER TABLE ONLY shopping.delivery_destinations
    ADD CONSTRAINT delivery_destinations_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY shopping.grants
    ADD CONSTRAINT grants_pkey PRIMARY KEY (person_id, capability);

ALTER TABLE ONLY shopping.hub_receipts
    ADD CONSTRAINT hub_receipts_pkey PRIMARY KEY (id);

ALTER TABLE ONLY shopping.hub_receipts
    ADD CONSTRAINT hub_receipts_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY shopping.legacy_hub_attestations
    ADD CONSTRAINT legacy_hub_attestations_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY shopping.purchase_attempts
    ADD CONSTRAINT purchase_attempts_command_id_key UNIQUE (command_id);

ALTER TABLE ONLY shopping.purchase_attempts
    ADD CONSTRAINT purchase_attempts_pkey PRIMARY KEY (id);

ALTER TABLE ONLY shopping.purchase_events
    ADD CONSTRAINT purchase_events_pkey PRIMARY KEY (attempt_id, status);

ALTER TABLE ONLY shopping.quotes
    ADD CONSTRAINT quotes_pkey PRIMARY KEY (id);

ALTER TABLE ONLY shopping.quotes
    ADD CONSTRAINT quotes_request_id_revision_key UNIQUE (request_id, revision);

ALTER TABLE ONLY shopping.requests
    ADD CONSTRAINT requests_pkey PRIMARY KEY (id);

ALTER TABLE ONLY shopping.purchase_attempts
    ADD CONSTRAINT shopping_attempt_request_id UNIQUE (request_id, id);

ALTER TABLE ONLY shopping.requests
    ADD CONSTRAINT shopping_request_creation_key UNIQUE (customer_person_id, creation_key);

ALTER TABLE ONLY shopping.site_publishers
    ADD CONSTRAINT site_publishers_pkey PRIMARY KEY (person_id);

ALTER TABLE ONLY shopping.site_revisions
    ADD CONSTRAINT site_revisions_pkey PRIMARY KEY (site_id, revision);

ALTER TABLE ONLY shopping.sites
    ADD CONSTRAINT sites_creation_key_key UNIQUE (creation_key);

ALTER TABLE ONLY shopping.sites
    ADD CONSTRAINT sites_domain_key UNIQUE (domain);

ALTER TABLE ONLY shopping.sites
    ADD CONSTRAINT sites_pkey PRIMARY KEY (id);

CREATE INDEX shopping_requests_customer_idx ON shopping.requests USING btree (customer_person_id, id DESC);

CREATE INDEX shopping_requests_state_idx ON shopping.requests USING btree (state, id DESC);
