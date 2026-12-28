-- +goose Up
ALTER TABLE ONLY operators.operators
    ADD CONSTRAINT operators_person_id_key UNIQUE (person_id);

ALTER TABLE ONLY operators.operators
    ADD CONSTRAINT operators_pkey PRIMARY KEY (id);
