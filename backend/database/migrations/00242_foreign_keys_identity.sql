-- +goose Up
ALTER TABLE ONLY identity.store_access_grants
    ADD CONSTRAINT grants_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY identity.store_access_grants
    ADD CONSTRAINT grants_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY identity.identity_links
    ADD CONSTRAINT identity_links_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY identity.store_staff_grants
    ADD CONSTRAINT store_staff_grants_granted_by_fkey FOREIGN KEY (granted_by) REFERENCES identity.people(id);

ALTER TABLE ONLY identity.store_staff_grants
    ADD CONSTRAINT store_staff_grants_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY identity.store_staff_grants
    ADD CONSTRAINT store_staff_grants_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);
