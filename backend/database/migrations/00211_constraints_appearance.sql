-- +goose Up
ALTER TABLE ONLY appearance.applications
    ADD CONSTRAINT applications_pkey PRIMARY KEY (app);

ALTER TABLE ONLY appearance.personal
    ADD CONSTRAINT personal_pkey PRIMARY KEY (person_id);

ALTER TABLE ONLY appearance.publications
    ADD CONSTRAINT publications_pkey PRIMARY KEY (app, revision);
