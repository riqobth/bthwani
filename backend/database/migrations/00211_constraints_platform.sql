-- +goose Up
ALTER TABLE ONLY appearance.applications
    ADD CONSTRAINT applications_pkey PRIMARY KEY (app);

ALTER TABLE ONLY appearance.personal
    ADD CONSTRAINT personal_pkey PRIMARY KEY (person_id);

ALTER TABLE ONLY appearance.publications
    ADD CONSTRAINT publications_pkey PRIMARY KEY (app, revision);

ALTER TABLE ONLY content.banner_image_history
    ADD CONSTRAINT banner_image_history_pkey PRIMARY KEY (banner_id, banner_revision);

ALTER TABLE ONLY content.banners
    ADD CONSTRAINT banners_pkey PRIMARY KEY (id);

ALTER TABLE ONLY content.category_icons
    ADD CONSTRAINT category_icons_pkey PRIMARY KEY (digest);

ALTER TABLE ONLY developer.api_credentials
    ADD CONSTRAINT api_credentials_key_prefix_key UNIQUE (key_prefix);

ALTER TABLE ONLY developer.api_credentials
    ADD CONSTRAINT api_credentials_pkey PRIMARY KEY (id);

ALTER TABLE ONLY developer.grants
    ADD CONSTRAINT grants_pkey PRIMARY KEY (person_id, capability);

ALTER TABLE ONLY developer.scope_grants
    ADD CONSTRAINT scope_grants_pkey PRIMARY KEY (person_id, capability, owner_scope);

ALTER TABLE ONLY developer.webhook_deliveries
    ADD CONSTRAINT webhook_deliveries_endpoint_id_event_id_attempt_key UNIQUE (endpoint_id, event_id, attempt);

ALTER TABLE ONLY developer.webhook_deliveries
    ADD CONSTRAINT webhook_deliveries_pkey PRIMARY KEY (id);

ALTER TABLE ONLY developer.webhook_endpoints
    ADD CONSTRAINT webhook_endpoints_pkey PRIMARY KEY (id);

ALTER TABLE ONLY discovery.offer_favorites
    ADD CONSTRAINT offer_favorites_pkey PRIMARY KEY (customer_id, item_id);

ALTER TABLE ONLY discovery.store_favorites
    ADD CONSTRAINT store_favorites_pkey PRIMARY KEY (customer_id, store_id);

ALTER TABLE ONLY discovery.store_ratings
    ADD CONSTRAINT store_ratings_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY discovery.store_reviews
    ADD CONSTRAINT store_reviews_order_id_key UNIQUE (order_id);

ALTER TABLE ONLY discovery.store_reviews
    ADD CONSTRAINT store_reviews_pkey PRIMARY KEY (id);

ALTER TABLE ONLY geography.cities
    ADD CONSTRAINT cities_pkey PRIMARY KEY (id);

ALTER TABLE ONLY geography.city_operating_hours
    ADD CONSTRAINT city_operating_hours_pkey PRIMARY KEY (city_id);

ALTER TABLE ONLY geography.customer_addresses
    ADD CONSTRAINT customer_addresses_pkey PRIMARY KEY (id);

ALTER TABLE ONLY geography.service_areas
    ADD CONSTRAINT service_areas_pkey PRIMARY KEY (id);

ALTER TABLE ONLY identity.store_access_grants
    ADD CONSTRAINT grants_pkey PRIMARY KEY (person_id, store_id);

ALTER TABLE ONLY identity.identity_links
    ADD CONSTRAINT identity_links_person_id_key UNIQUE (person_id);

ALTER TABLE ONLY identity.identity_links
    ADD CONSTRAINT identity_links_pkey PRIMARY KEY (provider_subject);

ALTER TABLE ONLY identity.people
    ADD CONSTRAINT people_pkey PRIMARY KEY (id);

ALTER TABLE ONLY identity.retired_subjects
    ADD CONSTRAINT retired_subjects_pkey PRIMARY KEY (provider_subject);

ALTER TABLE ONLY identity.store_staff_grants
    ADD CONSTRAINT store_staff_grants_pkey PRIMARY KEY (store_id, person_id);

ALTER TABLE ONLY notifications.address_arrival_bells
    ADD CONSTRAINT address_arrival_bells_pkey PRIMARY KEY (address_id);

ALTER TABLE ONLY notifications.android_devices
    ADD CONSTRAINT android_devices_pkey PRIMARY KEY (installation_id);

ALTER TABLE ONLY notifications.android_devices
    ADD CONSTRAINT android_devices_token_key UNIQUE (token);

ALTER TABLE ONLY notifications.order_push_queue
    ADD CONSTRAINT order_push_queue_installation_id_message_id_key UNIQUE (installation_id, message_id);

ALTER TABLE ONLY notifications.order_push_queue
    ADD CONSTRAINT order_push_queue_installation_id_offer_order_id_offer_expir_key UNIQUE (installation_id, offer_order_id, offer_expires_at);

ALTER TABLE ONLY notifications.order_push_queue
    ADD CONSTRAINT order_push_queue_pkey PRIMARY KEY (id);

ALTER TABLE ONLY operators.operators
    ADD CONSTRAINT operators_person_id_key UNIQUE (person_id);

ALTER TABLE ONLY operators.operators
    ADD CONSTRAINT operators_pkey PRIMARY KEY (id);

ALTER TABLE ONLY support.cases
    ADD CONSTRAINT cases_customer_id_request_id_key UNIQUE (customer_id, request_id);

ALTER TABLE ONLY support.cases
    ADD CONSTRAINT cases_pkey PRIMARY KEY (id);

ALTER TABLE ONLY support.escalations
    ADD CONSTRAINT escalations_pkey PRIMARY KEY (case_id);

ALTER TABLE ONLY support.internal_notes
    ADD CONSTRAINT internal_notes_case_id_operator_id_request_id_key UNIQUE (case_id, operator_id, request_id);

ALTER TABLE ONLY support.internal_notes
    ADD CONSTRAINT internal_notes_pkey PRIMARY KEY (id);

ALTER TABLE ONLY support.messages
    ADD CONSTRAINT messages_case_id_actor_id_role_request_id_key UNIQUE (case_id, actor_id, role, request_id);

ALTER TABLE ONLY support.messages
    ADD CONSTRAINT messages_pkey PRIMARY KEY (id);

ALTER TABLE ONLY support.notifications
    ADD CONSTRAINT notifications_message_id_key UNIQUE (message_id);

ALTER TABLE ONLY support.notifications
    ADD CONSTRAINT notifications_pkey PRIMARY KEY (id);

CREATE INDEX banners_published_idx ON content.banners USING btree (sort_order, id DESC) WHERE (status = 'published'::text);

CREATE INDEX api_credentials_owner_scope_idx ON developer.api_credentials USING btree (owner_scope, state);

CREATE INDEX webhook_deliveries_status_retry_idx ON developer.webhook_deliveries USING btree (status, next_retry_at);

CREATE INDEX webhook_endpoints_owner_scope_idx ON developer.webhook_endpoints USING btree (owner_scope, state);

CREATE INDEX store_ratings_store_idx ON discovery.store_ratings USING btree (store_id);

CREATE INDEX store_reviews_pending_idx ON discovery.store_reviews USING btree (id DESC) WHERE (state = 'pending'::text);

CREATE INDEX store_reviews_published_idx ON discovery.store_reviews USING btree (id DESC) WHERE (state = 'published'::text);

CREATE UNIQUE INDEX customer_addresses_one_default ON geography.customer_addresses USING btree (person_id) WHERE is_default;

CREATE INDEX customer_addresses_person_idx ON geography.customer_addresses USING btree (person_id, is_default DESC, id DESC);

CREATE UNIQUE INDEX geography_city_identity ON geography.cities USING btree (country_code, lower(name));

CREATE UNIQUE INDEX geography_service_area_identity ON geography.service_areas USING btree (city_id, lower(name));

CREATE INDEX geography_service_areas_city_idx ON geography.service_areas USING btree (city_id, id);

CREATE INDEX store_staff_grants_person_idx ON identity.store_staff_grants USING btree (person_id, store_id);

CREATE INDEX support_cases_customer_idx ON support.cases USING btree (customer_id, id DESC);

CREATE INDEX support_cases_order_idx ON support.cases USING btree (order_id, id);

CREATE INDEX support_internal_notes_page_idx ON support.internal_notes USING btree (case_id, id DESC);

CREATE INDEX support_messages_case_idx ON support.messages USING btree (case_id, id);

CREATE INDEX support_notification_history_idx ON support.notifications USING btree (customer_id, id DESC);

CREATE UNIQUE INDEX support_notification_resolution_idx ON support.notifications USING btree (case_id) WHERE (kind = 'resolved'::text);

CREATE INDEX support_notification_unread_idx ON support.notifications USING btree (customer_id, id DESC) WHERE (read_at IS NULL);
