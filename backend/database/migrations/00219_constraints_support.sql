-- +goose Up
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

CREATE INDEX support_cases_customer_idx ON support.cases USING btree (customer_id, id DESC);

CREATE INDEX support_cases_order_idx ON support.cases USING btree (order_id, id);

CREATE INDEX support_internal_notes_page_idx ON support.internal_notes USING btree (case_id, id DESC);

CREATE INDEX support_messages_case_idx ON support.messages USING btree (case_id, id);

CREATE INDEX support_notification_history_idx ON support.notifications USING btree (customer_id, id DESC);

CREATE UNIQUE INDEX support_notification_resolution_idx ON support.notifications USING btree (case_id) WHERE (kind = 'resolved'::text);

CREATE INDEX support_notification_unread_idx ON support.notifications USING btree (customer_id, id DESC) WHERE (read_at IS NULL);
