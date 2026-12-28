-- +goose Up
ALTER TABLE ONLY mobility.rides
    ADD CONSTRAINT rides_customer_person_id_request_id_key UNIQUE (customer_person_id, request_id);

ALTER TABLE ONLY mobility.rides
    ADD CONSTRAINT rides_pkey PRIMARY KEY (id);

CREATE INDEX rides_captain_idx ON mobility.rides USING btree (captain_person_id, id DESC) WHERE (captain_person_id IS NOT NULL);

CREATE INDEX rides_customer_idx ON mobility.rides USING btree (customer_person_id, id DESC);
