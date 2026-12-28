-- +goose Up
ALTER TABLE ONLY logistics.parcel_policy_head
    ADD CONSTRAINT parcel_policy_head_version_fkey FOREIGN KEY (version) REFERENCES logistics.parcel_policy_versions(version);

ALTER TABLE ONLY logistics.parcel_policy_versions
    ADD CONSTRAINT parcel_policy_versions_published_by_fkey FOREIGN KEY (published_by) REFERENCES identity.people(id);

ALTER TABLE ONLY logistics.parcel_requests
    ADD CONSTRAINT parcel_requests_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY logistics.parcel_requests
    ADD CONSTRAINT parcel_requests_customer_person_id_fkey FOREIGN KEY (customer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY logistics.parcel_requests
    ADD CONSTRAINT parcel_requests_parcel_policy_version_fkey FOREIGN KEY (parcel_policy_version) REFERENCES logistics.parcel_policy_versions(version);

ALTER TABLE ONLY logistics.parcel_requests
    ADD CONSTRAINT parcel_requests_reservation_id_fkey FOREIGN KEY (reservation_id) REFERENCES fulfillment.vehicle_assignment_reservations(id);
