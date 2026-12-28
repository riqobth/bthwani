-- +goose Up
ALTER TABLE ONLY developer.api_credentials
    ADD CONSTRAINT api_credentials_created_by_fkey FOREIGN KEY (created_by) REFERENCES identity.people(id);

ALTER TABLE ONLY developer.grants
    ADD CONSTRAINT grants_granted_by_fkey FOREIGN KEY (granted_by) REFERENCES identity.people(id);

ALTER TABLE ONLY developer.grants
    ADD CONSTRAINT grants_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY developer.scope_grants
    ADD CONSTRAINT scope_grants_person_id_capability_fkey FOREIGN KEY (person_id, capability) REFERENCES developer.grants(person_id, capability);

ALTER TABLE ONLY developer.webhook_deliveries
    ADD CONSTRAINT webhook_deliveries_endpoint_id_fkey FOREIGN KEY (endpoint_id) REFERENCES developer.webhook_endpoints(id);

ALTER TABLE ONLY developer.webhook_endpoints
    ADD CONSTRAINT webhook_endpoints_created_by_fkey FOREIGN KEY (created_by) REFERENCES identity.people(id);
