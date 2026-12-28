-- +goose Up
ALTER TABLE ONLY developer.api_credentials
    ADD CONSTRAINT api_credentials_key_prefix_key UNIQUE (key_prefix);

ALTER TABLE ONLY developer.api_credentials
    ADD CONSTRAINT api_credentials_pkey PRIMARY KEY (id);

ALTER TABLE ONLY developer.grants
    ADD CONSTRAINT grants_pkey PRIMARY KEY (person_id, capability);

ALTER TABLE ONLY developer.scope_grants
    ADD CONSTRAINT scope_grants_pkey PRIMARY KEY (person_id, capability, owner_scope);

ALTER TABLE ONLY developer.webhook_deliveries
    ADD CONSTRAINT webhook_deliveries_endpoint_id_event_id_attempt_key UNIQUE (endpoint_id, event_id, attempt);

ALTER TABLE ONLY developer.webhook_deliveries
    ADD CONSTRAINT webhook_deliveries_pkey PRIMARY KEY (id);

ALTER TABLE ONLY developer.webhook_endpoints
    ADD CONSTRAINT webhook_endpoints_pkey PRIMARY KEY (id);

CREATE INDEX api_credentials_owner_scope_idx ON developer.api_credentials USING btree (owner_scope, state);

CREATE INDEX webhook_deliveries_status_retry_idx ON developer.webhook_deliveries USING btree (status, next_retry_at);

CREATE INDEX webhook_endpoints_owner_scope_idx ON developer.webhook_endpoints USING btree (owner_scope, state);
