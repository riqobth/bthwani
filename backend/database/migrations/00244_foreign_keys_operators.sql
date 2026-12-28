-- +goose Up
ALTER TABLE ONLY operators.operators
    ADD CONSTRAINT operators_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);
