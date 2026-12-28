-- +goose Up
ALTER TABLE ONLY geography.cities
    ADD CONSTRAINT cities_created_by_fkey FOREIGN KEY (created_by) REFERENCES identity.people(id);

ALTER TABLE ONLY geography.city_operating_hours
    ADD CONSTRAINT city_operating_hours_city_id_fkey FOREIGN KEY (city_id) REFERENCES geography.cities(id) ON DELETE CASCADE;

ALTER TABLE ONLY geography.customer_addresses
    ADD CONSTRAINT customer_addresses_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY geography.customer_addresses
    ADD CONSTRAINT customer_addresses_service_area_id_fkey FOREIGN KEY (service_area_id) REFERENCES geography.service_areas(id);

ALTER TABLE ONLY geography.service_areas
    ADD CONSTRAINT service_areas_city_id_fkey FOREIGN KEY (city_id) REFERENCES geography.cities(id);

ALTER TABLE ONLY geography.service_areas
    ADD CONSTRAINT service_areas_created_by_fkey FOREIGN KEY (created_by) REFERENCES identity.people(id);
