-- +goose Up
ALTER TABLE ONLY merchants.discovery_categories
    ADD CONSTRAINT discovery_categories_pkey PRIMARY KEY (id);

ALTER TABLE ONLY merchants.discovery_category_creations
    ADD CONSTRAINT discovery_category_creations_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY merchants.discovery_category_events
    ADD CONSTRAINT discovery_category_events_pkey PRIMARY KEY (id);

ALTER TABLE ONLY merchants.merchants
    ADD CONSTRAINT merchant_person_identity UNIQUE (id, person_id);

ALTER TABLE ONLY merchants.merchants
    ADD CONSTRAINT merchants_person_id_key UNIQUE (person_id);

ALTER TABLE ONLY merchants.merchants
    ADD CONSTRAINT merchants_pkey PRIMARY KEY (id);

ALTER TABLE ONLY merchants.store_appearance
    ADD CONSTRAINT store_appearance_pkey PRIMARY KEY (store_id);

ALTER TABLE ONLY merchants.store_appearance_publications
    ADD CONSTRAINT store_appearance_publications_pkey PRIMARY KEY (store_id, revision);

ALTER TABLE ONLY merchants.store_availability
    ADD CONSTRAINT store_availability_pkey PRIMARY KEY (store_id);

ALTER TABLE ONLY merchants.store_branches
    ADD CONSTRAINT store_branches_pkey PRIMARY KEY (store_id, id);

ALTER TABLE ONLY merchants.store_discovery_locations
    ADD CONSTRAINT store_discovery_locations_pkey PRIMARY KEY (store_id);

ALTER TABLE ONLY merchants.store_drafts
    ADD CONSTRAINT store_drafts_pkey PRIMARY KEY (store_id);

ALTER TABLE ONLY merchants.store_drafts
    ADD CONSTRAINT store_drafts_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY merchants.store_media_assets
    ADD CONSTRAINT store_media_assets_pkey PRIMARY KEY (store_id, kind, digest);

ALTER TABLE ONLY merchants.store_media_attestations
    ADD CONSTRAINT store_media_attestations_pkey PRIMARY KEY (store_id, revision);

ALTER TABLE ONLY merchants.store_media
    ADD CONSTRAINT store_media_pkey PRIMARY KEY (store_id);

ALTER TABLE ONLY merchants.store_media_publications
    ADD CONSTRAINT store_media_publications_pkey PRIMARY KEY (store_id, revision);

ALTER TABLE ONLY merchants.store_owners
    ADD CONSTRAINT store_owners_pkey PRIMARY KEY (store_id);

ALTER TABLE ONLY merchants.store_schedule_closures
    ADD CONSTRAINT store_schedule_closures_pkey PRIMARY KEY (store_id, local_date);

ALTER TABLE ONLY merchants.store_service_areas
    ADD CONSTRAINT store_service_areas_pkey PRIMARY KEY (store_id, service_area_id);

ALTER TABLE ONLY merchants.stores
    ADD CONSTRAINT stores_pkey PRIMARY KEY (id);

CREATE UNIQUE INDEX discovery_category_name ON merchants.discovery_categories USING btree (lower(name_ar));

CREATE UNIQUE INDEX store_branch_site ON merchants.store_branches USING btree (store_id, service_area_id, lower(address));

CREATE INDEX store_service_areas_area_idx ON merchants.store_service_areas USING btree (service_area_id, store_id);
