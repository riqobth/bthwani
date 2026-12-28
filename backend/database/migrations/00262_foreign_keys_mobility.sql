-- +goose Up
ALTER TABLE ONLY mobility.rides
    ADD CONSTRAINT rides_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY mobility.rides
    ADD CONSTRAINT rides_customer_person_id_fkey FOREIGN KEY (customer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY mobility.rides
    ADD CONSTRAINT rides_reservation_id_fkey FOREIGN KEY (reservation_id) REFERENCES fulfillment.vehicle_assignment_reservations(id);
