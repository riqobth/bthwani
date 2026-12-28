-- +goose Up
ALTER TABLE ONLY geography.cities
    ADD CONSTRAINT cities_pkey PRIMARY KEY (id);

ALTER TABLE ONLY geography.city_operating_hours
    ADD CONSTRAINT city_operating_hours_pkey PRIMARY KEY (city_id);

ALTER TABLE ONLY geography.customer_addresses
    ADD CONSTRAINT customer_addresses_pkey PRIMARY KEY (id);

ALTER TABLE ONLY geography.service_areas
    ADD CONSTRAINT service_areas_pkey PRIMARY KEY (id);

CREATE UNIQUE INDEX customer_addresses_one_default ON geography.customer_addresses USING btree (person_id) WHERE is_default;

CREATE INDEX customer_addresses_person_idx ON geography.customer_addresses USING btree (person_id, is_default DESC, id DESC);

CREATE UNIQUE INDEX geography_city_identity ON geography.cities USING btree (country_code, lower(name));

CREATE UNIQUE INDEX geography_service_area_identity ON geography.service_areas USING btree (city_id, lower(name));

CREATE INDEX geography_service_areas_city_idx ON geography.service_areas USING btree (city_id, id);
