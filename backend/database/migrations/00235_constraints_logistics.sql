-- +goose Up
ALTER TABLE ONLY logistics.parcel_policy_head
    ADD CONSTRAINT parcel_policy_head_pkey PRIMARY KEY (singleton);

ALTER TABLE ONLY logistics.parcel_policy_versions
    ADD CONSTRAINT parcel_policy_versions_pkey PRIMARY KEY (version);

ALTER TABLE ONLY logistics.parcel_policy_versions
    ADD CONSTRAINT parcel_policy_versions_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY logistics.parcel_requests
    ADD CONSTRAINT parcel_requests_customer_person_id_request_id_key UNIQUE (customer_person_id, request_id);

ALTER TABLE ONLY logistics.parcel_requests
    ADD CONSTRAINT parcel_requests_pkey PRIMARY KEY (id);

CREATE INDEX parcel_requests_captain_idx ON logistics.parcel_requests USING btree (captain_person_id, id DESC) WHERE (captain_person_id IS NOT NULL);

CREATE INDEX parcel_requests_customer_idx ON logistics.parcel_requests USING btree (customer_person_id, id DESC);
