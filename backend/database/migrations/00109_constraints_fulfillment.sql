-- +goose Up
ALTER TABLE ONLY fulfillment.arrival_challenges
    ADD CONSTRAINT arrival_challenges_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY fulfillment.assignment_documents
    ADD CONSTRAINT assignment_documents_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.captain_maintenance_reminders
    ADD CONSTRAINT captain_maintenance_reminders_pkey PRIMARY KEY (captain_person_id);

ALTER TABLE ONLY fulfillment.captain_vehicle_documents
    ADD CONSTRAINT captain_vehicle_documents_pkey PRIMARY KEY (captain_person_id, doc_type);

ALTER TABLE ONLY fulfillment.captain_vehicles
    ADD CONSTRAINT captain_vehicles_pkey PRIMARY KEY (captain_person_id);

ALTER TABLE ONLY fulfillment.captains
    ADD CONSTRAINT captains_pkey PRIMARY KEY (person_id);

ALTER TABLE ONLY fulfillment.deliveries
    ADD CONSTRAINT deliveries_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY fulfillment.delivery_arrivals
    ADD CONSTRAINT delivery_arrivals_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY fulfillment.events
    ADD CONSTRAINT events_pkey PRIMARY KEY (order_id, revision);

ALTER TABLE ONLY fulfillment.legacy_active_task_inventory
    ADD CONSTRAINT legacy_active_task_inventory_pkey PRIMARY KEY (kind, task_id);

ALTER TABLE ONLY fulfillment.legacy_vehicle_hold_bindings
    ADD CONSTRAINT legacy_vehicle_hold_bindings_pkey PRIMARY KEY (legacy_hold_id);

ALTER TABLE ONLY fulfillment.live_locations
    ADD CONSTRAINT live_locations_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY fulfillment.location_session_revocations
    ADD CONSTRAINT location_session_revocations_pkey PRIMARY KEY (order_id, captain_id, session_id);

ALTER TABLE ONLY fulfillment.location_sessions
    ADD CONSTRAINT location_sessions_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY fulfillment.memberships
    ADD CONSTRAINT memberships_pkey PRIMARY KEY (person_id, store_id);

ALTER TABLE ONLY fulfillment.pickup_locations
    ADD CONSTRAINT pickup_locations_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY fulfillment.registered_vehicle_holds
    ADD CONSTRAINT registered_vehicle_holds_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.registered_vehicles
    ADD CONSTRAINT registered_vehicles_legacy_captain_id_key UNIQUE (legacy_captain_id);

ALTER TABLE ONLY fulfillment.registered_vehicles
    ADD CONSTRAINT registered_vehicles_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.shopping_group_commands
    ADD CONSTRAINT shopping_group_commands_pkey PRIMARY KEY (actor_id, request_id);

ALTER TABLE ONLY fulfillment.shopping_group_events
    ADD CONSTRAINT shopping_group_events_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.shopping_group_items
    ADD CONSTRAINT shopping_group_items_pkey PRIMARY KEY (group_id, request_id);

ALTER TABLE ONLY fulfillment.shopping_group_proof_commands
    ADD CONSTRAINT shopping_group_proof_commands_pkey PRIMARY KEY (actor_id, command_id);

ALTER TABLE ONLY fulfillment.shopping_group_proofs
    ADD CONSTRAINT shopping_group_proofs_code_digest_key UNIQUE (code_digest);

ALTER TABLE ONLY fulfillment.shopping_group_proofs
    ADD CONSTRAINT shopping_group_proofs_code_key UNIQUE (code);

ALTER TABLE ONLY fulfillment.shopping_group_proofs
    ADD CONSTRAINT shopping_group_proofs_pkey PRIMARY KEY (group_id, request_id);

ALTER TABLE ONLY fulfillment.shopping_groups
    ADD CONSTRAINT shopping_groups_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.shopping_groups
    ADD CONSTRAINT shopping_groups_reservation_id_key UNIQUE (reservation_id);

ALTER TABLE ONLY fulfillment.shopping_legacy_custody
    ADD CONSTRAINT shopping_legacy_custody_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY fulfillment.vehicle_assignment_activation
    ADD CONSTRAINT vehicle_assignment_activation_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.vehicle_assignment_commands
    ADD CONSTRAINT vehicle_assignment_commands_pkey PRIMARY KEY (actor_id, request_id);

ALTER TABLE ONLY fulfillment.vehicle_assignment_document_reviewers
    ADD CONSTRAINT vehicle_assignment_document_reviewers_pkey PRIMARY KEY (person_id);

ALTER TABLE ONLY fulfillment.vehicle_assignment_operators
    ADD CONSTRAINT vehicle_assignment_operators_pkey PRIMARY KEY (person_id);

ALTER TABLE ONLY fulfillment.vehicle_assignment_reservations
    ADD CONSTRAINT vehicle_assignment_reservations_kind_task_id_claim_revision_key UNIQUE (kind, task_id, claim_revision);

ALTER TABLE ONLY fulfillment.vehicle_assignment_reservations
    ADD CONSTRAINT vehicle_assignment_reservations_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.vehicle_document_review_history
    ADD CONSTRAINT vehicle_document_review_history_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.vehicle_fuel_reports
    ADD CONSTRAINT vehicle_fuel_reports_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.vehicle_fuel_reports
    ADD CONSTRAINT vehicle_fuel_reports_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY fulfillment.vehicle_identity_authorities
    ADD CONSTRAINT vehicle_identity_authorities_pkey PRIMARY KEY (namespace);

ALTER TABLE ONLY fulfillment.vehicle_inspection_reports
    ADD CONSTRAINT vehicle_inspection_reports_captain_person_id_request_id_key UNIQUE (captain_person_id, request_id);

ALTER TABLE ONLY fulfillment.vehicle_inspection_reports
    ADD CONSTRAINT vehicle_inspection_reports_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.vehicle_policy_publishers
    ADD CONSTRAINT vehicle_policy_publishers_pkey PRIMARY KEY (person_id);

ALTER TABLE ONLY fulfillment.vehicle_registry_commands
    ADD CONSTRAINT vehicle_registry_commands_pkey PRIMARY KEY (actor_id, request_id);

ALTER TABLE ONLY fulfillment.vehicle_registry_history
    ADD CONSTRAINT vehicle_registry_history_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.vehicle_registry_history
    ADD CONSTRAINT vehicle_registry_history_vehicle_id_revision_key UNIQUE (vehicle_id, revision);

ALTER TABLE ONLY fulfillment.vehicle_registry_reviewers
    ADD CONSTRAINT vehicle_registry_reviewers_pkey PRIMARY KEY (person_id);

ALTER TABLE ONLY fulfillment.vehicle_registry_selections
    ADD CONSTRAINT vehicle_registry_selections_pkey PRIMARY KEY (captain_person_id);

ALTER TABLE ONLY fulfillment.vehicle_safety_holds
    ADD CONSTRAINT vehicle_safety_holds_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.vehicle_safety_holds
    ADD CONSTRAINT vehicle_safety_holds_place_request_id_key UNIQUE (place_request_id);

ALTER TABLE ONLY fulfillment.vehicle_safety_holds
    ADD CONSTRAINT vehicle_safety_holds_release_request_id_key UNIQUE (release_request_id);

ALTER TABLE ONLY fulfillment.vehicle_safety_officers
    ADD CONSTRAINT vehicle_safety_officers_pkey PRIMARY KEY (person_id);

ALTER TABLE ONLY fulfillment.vehicle_service_policies
    ADD CONSTRAINT vehicle_service_policies_pkey PRIMARY KEY (service, version);

ALTER TABLE ONLY fulfillment.vehicle_service_policy_heads
    ADD CONSTRAINT vehicle_service_policy_heads_pkey PRIMARY KEY (service);

ALTER TABLE ONLY logistics.parcel_policy_head
    ADD CONSTRAINT parcel_policy_head_pkey PRIMARY KEY (singleton);

ALTER TABLE ONLY logistics.parcel_policy_versions
    ADD CONSTRAINT parcel_policy_versions_pkey PRIMARY KEY (version);

ALTER TABLE ONLY logistics.parcel_policy_versions
    ADD CONSTRAINT parcel_policy_versions_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY logistics.parcel_requests
    ADD CONSTRAINT parcel_requests_customer_person_id_request_id_key UNIQUE (customer_person_id, request_id);

ALTER TABLE ONLY logistics.parcel_requests
    ADD CONSTRAINT parcel_requests_pkey PRIMARY KEY (id);

ALTER TABLE ONLY mobility.rides
    ADD CONSTRAINT rides_customer_person_id_request_id_key UNIQUE (customer_person_id, request_id);

ALTER TABLE ONLY mobility.rides
    ADD CONSTRAINT rides_pkey PRIMARY KEY (id);

CREATE INDEX assignment_documents_captain_idx ON fulfillment.assignment_documents USING btree (captain_person_id, id DESC);

CREATE INDEX assignment_documents_vehicle_idx ON fulfillment.assignment_documents USING btree (vehicle_id, id DESC) WHERE (vehicle_id IS NOT NULL);

CREATE UNIQUE INDEX captain_one_active_delivery_idx ON fulfillment.deliveries USING btree (captain_id) WHERE (assignment_fenced AND (captain_id IS NOT NULL) AND (stage = ANY (ARRAY['assigned'::text, 'authorized'::text, 'picked_up'::text])));

CREATE INDEX completed_captain_deliveries ON fulfillment.deliveries USING btree (captain_id, order_id DESC) WHERE (stage = 'delivered'::text);

CREATE INDEX operator_deliveries_stage_order_idx ON fulfillment.deliveries USING btree (stage, order_id DESC);

CREATE UNIQUE INDEX registered_vehicle_holds_active_vehicle_idx ON fulfillment.registered_vehicle_holds USING btree (vehicle_id) WHERE (released_at IS NULL);

CREATE INDEX registered_vehicle_holds_vehicle_idx ON fulfillment.registered_vehicle_holds USING btree (vehicle_id, id DESC);

CREATE UNIQUE INDEX registered_vehicle_identity ON fulfillment.registered_vehicles USING btree (identity_namespace, identity_reference) WHERE (identity_reference IS NOT NULL);

CREATE INDEX registered_vehicles_captain ON fulfillment.registered_vehicles USING btree (captain_person_id, id DESC);

CREATE UNIQUE INDEX shopping_group_active_request ON fulfillment.shopping_group_items USING btree (request_id) WHERE (state = ANY (ARRAY['offered'::text, 'at_hub'::text, 'release_pending'::text, 'in_transit'::text, 'return_pending'::text]));

CREATE INDEX shopping_group_finance_events ON fulfillment.shopping_group_events USING btree (id DESC) WHERE (action = ANY (ARRAY['confirm_delivery'::text, 'receive_return'::text]));

CREATE UNIQUE INDEX vehicle_assignment_active_captain_idx ON fulfillment.vehicle_assignment_reservations USING btree (captain_person_id) WHERE (released_at IS NULL);

CREATE UNIQUE INDEX vehicle_assignment_active_task_idx ON fulfillment.vehicle_assignment_reservations USING btree (kind, task_id) WHERE (released_at IS NULL);

CREATE UNIQUE INDEX vehicle_assignment_active_vehicle_idx ON fulfillment.vehicle_assignment_reservations USING btree (vehicle_id) WHERE (released_at IS NULL);

CREATE INDEX vehicle_inspection_history_captain_idx ON fulfillment.vehicle_inspection_reports USING btree (captain_person_id, reported_at DESC, id DESC);

CREATE INDEX vehicle_inspection_history_idx ON fulfillment.vehicle_inspection_reports USING btree (reported_at DESC, id DESC);

CREATE UNIQUE INDEX vehicle_safety_holds_active_captain_idx ON fulfillment.vehicle_safety_holds USING btree (captain_person_id) WHERE (released_at IS NULL);

CREATE INDEX parcel_requests_captain_idx ON logistics.parcel_requests USING btree (captain_person_id, id DESC) WHERE (captain_person_id IS NOT NULL);

CREATE INDEX parcel_requests_customer_idx ON logistics.parcel_requests USING btree (customer_person_id, id DESC);

CREATE INDEX rides_captain_idx ON mobility.rides USING btree (captain_person_id, id DESC) WHERE (captain_person_id IS NOT NULL);

CREATE INDEX rides_customer_idx ON mobility.rides USING btree (customer_person_id, id DESC);
