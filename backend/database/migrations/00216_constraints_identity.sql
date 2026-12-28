-- +goose Up
ALTER TABLE ONLY identity.store_access_grants
    ADD CONSTRAINT grants_pkey PRIMARY KEY (person_id, store_id);

ALTER TABLE ONLY identity.identity_links
    ADD CONSTRAINT identity_links_person_id_key UNIQUE (person_id);

ALTER TABLE ONLY identity.identity_links
    ADD CONSTRAINT identity_links_pkey PRIMARY KEY (provider_subject);

ALTER TABLE ONLY identity.people
    ADD CONSTRAINT people_pkey PRIMARY KEY (id);

ALTER TABLE ONLY identity.retired_subjects
    ADD CONSTRAINT retired_subjects_pkey PRIMARY KEY (provider_subject);

ALTER TABLE ONLY identity.store_staff_grants
    ADD CONSTRAINT store_staff_grants_pkey PRIMARY KEY (store_id, person_id);

CREATE INDEX store_staff_grants_person_idx ON identity.store_staff_grants USING btree (person_id, store_id);
