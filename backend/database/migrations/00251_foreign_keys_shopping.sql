-- +goose Up
ALTER TABLE ONLY shopping.delivery_destinations
    ADD CONSTRAINT delivery_destinations_city_id_fkey FOREIGN KEY (city_id) REFERENCES geography.cities(id);

ALTER TABLE ONLY shopping.delivery_destinations
    ADD CONSTRAINT delivery_destinations_request_id_fkey FOREIGN KEY (request_id) REFERENCES shopping.requests(id);

ALTER TABLE ONLY shopping.delivery_destinations
    ADD CONSTRAINT delivery_destinations_service_area_id_fkey FOREIGN KEY (service_area_id) REFERENCES geography.service_areas(id);

ALTER TABLE ONLY shopping.grants
    ADD CONSTRAINT grants_granted_by_fkey FOREIGN KEY (granted_by) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.grants
    ADD CONSTRAINT grants_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.hub_receipts
    ADD CONSTRAINT hub_receipts_received_by_fkey FOREIGN KEY (received_by) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.hub_receipts
    ADD CONSTRAINT hub_receipts_request_id_fkey FOREIGN KEY (request_id) REFERENCES shopping.requests(id);

ALTER TABLE ONLY shopping.legacy_hub_attestations
    ADD CONSTRAINT legacy_hub_attestations_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.legacy_hub_attestations
    ADD CONSTRAINT legacy_hub_attestations_hub_receipt_id_fkey FOREIGN KEY (hub_receipt_id) REFERENCES shopping.hub_receipts(id);

ALTER TABLE ONLY shopping.legacy_hub_attestations
    ADD CONSTRAINT legacy_hub_attestations_purchase_attempt_id_fkey FOREIGN KEY (purchase_attempt_id) REFERENCES shopping.purchase_attempts(id);

ALTER TABLE ONLY shopping.legacy_hub_attestations
    ADD CONSTRAINT legacy_hub_attestations_request_id_fkey FOREIGN KEY (request_id) REFERENCES shopping.requests(id);

ALTER TABLE ONLY shopping.purchase_attempts
    ADD CONSTRAINT purchase_attempts_created_by_fkey FOREIGN KEY (created_by) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.purchase_attempts
    ADD CONSTRAINT purchase_attempts_request_id_fkey FOREIGN KEY (request_id) REFERENCES shopping.requests(id);

ALTER TABLE ONLY shopping.purchase_events
    ADD CONSTRAINT purchase_events_attempt_id_fkey FOREIGN KEY (attempt_id) REFERENCES shopping.purchase_attempts(id);

ALTER TABLE ONLY shopping.purchase_events
    ADD CONSTRAINT purchase_events_recorded_by_fkey FOREIGN KEY (recorded_by) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.quotes
    ADD CONSTRAINT quotes_created_by_fkey FOREIGN KEY (created_by) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.quotes
    ADD CONSTRAINT quotes_destination_request_id_fkey FOREIGN KEY (destination_request_id) REFERENCES shopping.delivery_destinations(request_id);

ALTER TABLE ONLY shopping.quotes
    ADD CONSTRAINT quotes_request_id_fkey FOREIGN KEY (request_id) REFERENCES shopping.requests(id);

ALTER TABLE ONLY shopping.requests
    ADD CONSTRAINT requests_customer_person_id_fkey FOREIGN KEY (customer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.requests
    ADD CONSTRAINT requests_site_id_fkey FOREIGN KEY (site_id) REFERENCES shopping.sites(id);

ALTER TABLE ONLY shopping.purchase_attempts
    ADD CONSTRAINT shopping_purchase_quote FOREIGN KEY (request_id, quote_revision) REFERENCES shopping.quotes(request_id, revision);

ALTER TABLE ONLY shopping.hub_receipts
    ADD CONSTRAINT shopping_receipt_attempt FOREIGN KEY (request_id, purchase_attempt_id) REFERENCES shopping.purchase_attempts(request_id, id);

ALTER TABLE ONLY shopping.site_publishers
    ADD CONSTRAINT site_publishers_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.site_revisions
    ADD CONSTRAINT site_revisions_publisher_id_fkey FOREIGN KEY (publisher_id) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.site_revisions
    ADD CONSTRAINT site_revisions_site_id_fkey FOREIGN KEY (site_id) REFERENCES shopping.sites(id);
