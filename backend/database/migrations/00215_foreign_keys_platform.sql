-- +goose Up
ALTER TABLE ONLY appearance.applications
    ADD CONSTRAINT applications_app_published_revision_fkey FOREIGN KEY (app, published_revision) REFERENCES appearance.publications(app, revision);

ALTER TABLE ONLY appearance.personal
    ADD CONSTRAINT personal_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY appearance.publications
    ADD CONSTRAINT publications_actor_fkey FOREIGN KEY (actor) REFERENCES identity.people(id);

ALTER TABLE ONLY appearance.publications
    ADD CONSTRAINT publications_app_fkey FOREIGN KEY (app) REFERENCES appearance.applications(app);

ALTER TABLE ONLY content.banner_image_history
    ADD CONSTRAINT banner_image_history_banner_id_fkey FOREIGN KEY (banner_id) REFERENCES content.banners(id);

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

ALTER TABLE ONLY discovery.offer_favorites
    ADD CONSTRAINT offer_favorites_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES identity.people(id);

ALTER TABLE ONLY discovery.offer_favorites
    ADD CONSTRAINT offer_favorites_item_id_fkey FOREIGN KEY (item_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY discovery.store_favorites
    ADD CONSTRAINT store_favorites_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES identity.people(id);

ALTER TABLE ONLY discovery.store_favorites
    ADD CONSTRAINT store_favorites_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY discovery.store_ratings
    ADD CONSTRAINT store_ratings_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES identity.people(id);

ALTER TABLE ONLY discovery.store_ratings
    ADD CONSTRAINT store_ratings_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY discovery.store_ratings
    ADD CONSTRAINT store_ratings_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY discovery.store_reviews
    ADD CONSTRAINT store_reviews_decided_by_fkey FOREIGN KEY (decided_by) REFERENCES identity.people(id);

ALTER TABLE ONLY discovery.store_reviews
    ADD CONSTRAINT store_reviews_order_id_fkey FOREIGN KEY (order_id) REFERENCES discovery.store_ratings(order_id);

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

ALTER TABLE ONLY operators.operators
    ADD CONSTRAINT operators_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY support.cases
    ADD CONSTRAINT cases_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES identity.people(id);

ALTER TABLE ONLY support.cases
    ADD CONSTRAINT cases_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY support.cases
    ADD CONSTRAINT cases_resolved_by_fkey FOREIGN KEY (resolved_by) REFERENCES identity.people(id);

ALTER TABLE ONLY support.escalations
    ADD CONSTRAINT escalations_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY support.escalations
    ADD CONSTRAINT escalations_case_id_fkey FOREIGN KEY (case_id) REFERENCES support.cases(id);

ALTER TABLE ONLY support.internal_notes
    ADD CONSTRAINT internal_notes_case_id_fkey FOREIGN KEY (case_id) REFERENCES support.cases(id);

ALTER TABLE ONLY support.internal_notes
    ADD CONSTRAINT internal_notes_operator_id_fkey FOREIGN KEY (operator_id) REFERENCES identity.people(id);

ALTER TABLE ONLY support.messages
    ADD CONSTRAINT messages_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY support.messages
    ADD CONSTRAINT messages_case_id_fkey FOREIGN KEY (case_id) REFERENCES support.cases(id);

ALTER TABLE ONLY support.notifications
    ADD CONSTRAINT notifications_case_id_fkey FOREIGN KEY (case_id) REFERENCES support.cases(id);

ALTER TABLE ONLY support.notifications
    ADD CONSTRAINT notifications_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES identity.people(id);

ALTER TABLE ONLY support.notifications
    ADD CONSTRAINT notifications_message_id_fkey FOREIGN KEY (message_id) REFERENCES support.messages(id);
