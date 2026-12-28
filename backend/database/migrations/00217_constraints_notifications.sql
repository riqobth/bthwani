-- +goose Up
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
