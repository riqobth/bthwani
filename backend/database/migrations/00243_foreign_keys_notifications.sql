-- +goose Up
ALTER TABLE ONLY notifications.address_arrival_bells
    ADD CONSTRAINT address_arrival_bells_address_id_fkey FOREIGN KEY (address_id) REFERENCES geography.customer_addresses(id) ON DELETE CASCADE;

ALTER TABLE ONLY notifications.android_devices
    ADD CONSTRAINT android_devices_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY notifications.order_push_queue
    ADD CONSTRAINT order_push_queue_installation_id_fkey FOREIGN KEY (installation_id) REFERENCES notifications.android_devices(installation_id) ON DELETE CASCADE;

ALTER TABLE ONLY notifications.order_push_queue
    ADD CONSTRAINT order_push_queue_message_id_fkey FOREIGN KEY (message_id) REFERENCES commerce.order_messages(id);

ALTER TABLE ONLY notifications.order_push_queue
    ADD CONSTRAINT order_push_queue_offer_order_id_fkey FOREIGN KEY (offer_order_id) REFERENCES commerce.orders(id);
