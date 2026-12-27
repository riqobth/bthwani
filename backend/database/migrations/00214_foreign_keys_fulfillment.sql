-- +goose Up
ALTER TABLE ONLY fulfillment.arrival_challenges
    ADD CONSTRAINT arrival_challenges_captain_id_fkey FOREIGN KEY (captain_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.arrival_challenges
    ADD CONSTRAINT arrival_challenges_order_id_fkey FOREIGN KEY (order_id) REFERENCES fulfillment.deliveries(order_id);

ALTER TABLE ONLY fulfillment.assignment_documents
    ADD CONSTRAINT assignment_documents_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.assignment_documents
    ADD CONSTRAINT assignment_documents_reviewed_by_fkey FOREIGN KEY (reviewed_by) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.assignment_documents
    ADD CONSTRAINT assignment_documents_vehicle_id_fkey FOREIGN KEY (vehicle_id) REFERENCES fulfillment.registered_vehicles(id);

ALTER TABLE ONLY fulfillment.captain_maintenance_reminders
    ADD CONSTRAINT captain_maintenance_reminders_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.captain_vehicle_documents
    ADD CONSTRAINT captain_vehicle_documents_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captain_vehicles(captain_person_id);

ALTER TABLE ONLY fulfillment.captain_vehicles
    ADD CONSTRAINT captain_vehicles_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.captains
    ADD CONSTRAINT captains_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.deliveries
    ADD CONSTRAINT deliveries_captain_id_fkey FOREIGN KEY (captain_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.deliveries
    ADD CONSTRAINT deliveries_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY fulfillment.deliveries
    ADD CONSTRAINT deliveries_reservation_id_fkey FOREIGN KEY (reservation_id) REFERENCES fulfillment.vehicle_assignment_reservations(id);

ALTER TABLE ONLY fulfillment.deliveries
    ADD CONSTRAINT deliveries_target_captain_id_fkey FOREIGN KEY (target_captain_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.deliveries
    ADD CONSTRAINT deliveries_target_vehicle_id_fkey FOREIGN KEY (target_vehicle_id) REFERENCES fulfillment.registered_vehicles(id);

ALTER TABLE ONLY fulfillment.delivery_arrivals
    ADD CONSTRAINT delivery_arrivals_captain_id_fkey FOREIGN KEY (captain_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.delivery_arrivals
    ADD CONSTRAINT delivery_arrivals_contact_case_id_fkey FOREIGN KEY (contact_case_id) REFERENCES support.cases(id);

ALTER TABLE ONLY fulfillment.delivery_arrivals
    ADD CONSTRAINT delivery_arrivals_order_id_fkey FOREIGN KEY (order_id) REFERENCES fulfillment.deliveries(order_id);

ALTER TABLE ONLY fulfillment.delivery_arrivals
    ADD CONSTRAINT delivery_arrivals_resolved_by_fkey FOREIGN KEY (resolved_by) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.events
    ADD CONSTRAINT events_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.events
    ADD CONSTRAINT events_order_id_fkey FOREIGN KEY (order_id) REFERENCES fulfillment.deliveries(order_id);

ALTER TABLE ONLY fulfillment.legacy_active_task_inventory
    ADD CONSTRAINT legacy_active_task_inventory_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.legacy_vehicle_hold_bindings
    ADD CONSTRAINT legacy_vehicle_hold_bindings_legacy_hold_id_fkey FOREIGN KEY (legacy_hold_id) REFERENCES fulfillment.vehicle_safety_holds(id);

ALTER TABLE ONLY fulfillment.legacy_vehicle_hold_bindings
    ADD CONSTRAINT legacy_vehicle_hold_bindings_reconciled_by_fkey FOREIGN KEY (reconciled_by) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.legacy_vehicle_hold_bindings
    ADD CONSTRAINT legacy_vehicle_hold_bindings_vehicle_id_fkey FOREIGN KEY (vehicle_id) REFERENCES fulfillment.registered_vehicles(id);

ALTER TABLE ONLY fulfillment.live_locations
    ADD CONSTRAINT live_locations_captain_id_fkey FOREIGN KEY (captain_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.live_locations
    ADD CONSTRAINT live_locations_order_id_fkey FOREIGN KEY (order_id) REFERENCES fulfillment.deliveries(order_id);

ALTER TABLE ONLY fulfillment.location_session_revocations
    ADD CONSTRAINT location_session_revocations_captain_id_fkey FOREIGN KEY (captain_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.location_session_revocations
    ADD CONSTRAINT location_session_revocations_order_id_fkey FOREIGN KEY (order_id) REFERENCES fulfillment.deliveries(order_id) ON DELETE CASCADE;

ALTER TABLE ONLY fulfillment.location_sessions
    ADD CONSTRAINT location_sessions_captain_id_fkey FOREIGN KEY (captain_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.location_sessions
    ADD CONSTRAINT location_sessions_order_id_fkey FOREIGN KEY (order_id) REFERENCES fulfillment.deliveries(order_id);

ALTER TABLE ONLY fulfillment.memberships
    ADD CONSTRAINT memberships_person_id_fkey FOREIGN KEY (person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.memberships
    ADD CONSTRAINT memberships_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY fulfillment.pickup_locations
    ADD CONSTRAINT pickup_locations_order_id_fkey FOREIGN KEY (order_id) REFERENCES fulfillment.deliveries(order_id);

ALTER TABLE ONLY fulfillment.registered_vehicle_holds
    ADD CONSTRAINT registered_vehicle_holds_placed_by_fkey FOREIGN KEY (placed_by) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.registered_vehicle_holds
    ADD CONSTRAINT registered_vehicle_holds_released_by_fkey FOREIGN KEY (released_by) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.registered_vehicle_holds
    ADD CONSTRAINT registered_vehicle_holds_vehicle_id_fkey FOREIGN KEY (vehicle_id) REFERENCES fulfillment.registered_vehicles(id);

ALTER TABLE ONLY fulfillment.registered_vehicles
    ADD CONSTRAINT registered_vehicles_canonical_vehicle_id_fkey FOREIGN KEY (canonical_vehicle_id) REFERENCES fulfillment.registered_vehicles(id);

ALTER TABLE ONLY fulfillment.registered_vehicles
    ADD CONSTRAINT registered_vehicles_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.registered_vehicles
    ADD CONSTRAINT registered_vehicles_identity_namespace_fkey FOREIGN KEY (identity_namespace) REFERENCES fulfillment.vehicle_identity_authorities(namespace);

ALTER TABLE ONLY fulfillment.registered_vehicles
    ADD CONSTRAINT registered_vehicles_legacy_captain_id_fkey FOREIGN KEY (legacy_captain_id) REFERENCES fulfillment.captain_vehicles(captain_person_id);

ALTER TABLE ONLY fulfillment.shopping_group_commands
    ADD CONSTRAINT shopping_group_commands_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.shopping_group_events
    ADD CONSTRAINT shopping_group_events_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.shopping_group_events
    ADD CONSTRAINT shopping_group_events_group_id_fkey FOREIGN KEY (group_id) REFERENCES fulfillment.shopping_groups(id);

ALTER TABLE ONLY fulfillment.shopping_group_events
    ADD CONSTRAINT shopping_group_events_request_id_fkey FOREIGN KEY (request_id) REFERENCES shopping.requests(id);

ALTER TABLE ONLY fulfillment.shopping_group_items
    ADD CONSTRAINT shopping_group_items_group_id_fkey FOREIGN KEY (group_id) REFERENCES fulfillment.shopping_groups(id);

ALTER TABLE ONLY fulfillment.shopping_group_items
    ADD CONSTRAINT shopping_group_items_request_id_fkey FOREIGN KEY (request_id) REFERENCES shopping.requests(id);

ALTER TABLE ONLY fulfillment.shopping_group_proof_commands
    ADD CONSTRAINT shopping_group_proof_commands_actor_id_command_id_fkey FOREIGN KEY (actor_id, command_id) REFERENCES fulfillment.shopping_group_commands(actor_id, request_id);

ALTER TABLE ONLY fulfillment.shopping_group_proofs
    ADD CONSTRAINT shopping_group_proofs_confirmed_by_fkey FOREIGN KEY (confirmed_by) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.shopping_group_proofs
    ADD CONSTRAINT shopping_group_proofs_group_id_request_id_fkey FOREIGN KEY (group_id, request_id) REFERENCES fulfillment.shopping_group_items(group_id, request_id);

ALTER TABLE ONLY fulfillment.shopping_groups
    ADD CONSTRAINT shopping_groups_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.shopping_groups
    ADD CONSTRAINT shopping_groups_reservation_id_fkey FOREIGN KEY (reservation_id) REFERENCES fulfillment.vehicle_assignment_reservations(id);

ALTER TABLE ONLY fulfillment.shopping_groups
    ADD CONSTRAINT shopping_groups_selected_by_fkey FOREIGN KEY (selected_by) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.shopping_groups
    ADD CONSTRAINT shopping_groups_vehicle_id_fkey FOREIGN KEY (vehicle_id) REFERENCES fulfillment.registered_vehicles(id);

ALTER TABLE ONLY fulfillment.shopping_legacy_custody
    ADD CONSTRAINT shopping_legacy_custody_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.shopping_legacy_custody
    ADD CONSTRAINT shopping_legacy_custody_request_id_fkey FOREIGN KEY (request_id) REFERENCES shopping.requests(id);

ALTER TABLE ONLY fulfillment.shopping_legacy_custody
    ADD CONSTRAINT shopping_legacy_custody_resolved_by_fkey FOREIGN KEY (resolved_by) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_assignment_activation
    ADD CONSTRAINT vehicle_assignment_activation_activated_by_fkey FOREIGN KEY (activated_by) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_assignment_commands
    ADD CONSTRAINT vehicle_assignment_commands_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_assignment_document_reviewers
    ADD CONSTRAINT vehicle_assignment_document_reviewers_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_assignment_operators
    ADD CONSTRAINT vehicle_assignment_operators_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_assignment_reservations
    ADD CONSTRAINT vehicle_assignment_reservations_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.vehicle_assignment_reservations
    ADD CONSTRAINT vehicle_assignment_reservations_vehicle_id_fkey FOREIGN KEY (vehicle_id) REFERENCES fulfillment.registered_vehicles(id);

ALTER TABLE ONLY fulfillment.vehicle_document_review_history
    ADD CONSTRAINT vehicle_document_review_history_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captain_vehicles(captain_person_id);

ALTER TABLE ONLY fulfillment.vehicle_fuel_reports
    ADD CONSTRAINT vehicle_fuel_reports_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captain_vehicles(captain_person_id);

ALTER TABLE ONLY fulfillment.vehicle_fuel_reports
    ADD CONSTRAINT vehicle_fuel_reports_operator_person_id_fkey FOREIGN KEY (operator_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_inspection_reports
    ADD CONSTRAINT vehicle_inspection_reports_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captain_vehicles(captain_person_id);

ALTER TABLE ONLY fulfillment.vehicle_policy_publishers
    ADD CONSTRAINT vehicle_policy_publishers_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_registry_commands
    ADD CONSTRAINT vehicle_registry_commands_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_registry_history
    ADD CONSTRAINT vehicle_registry_history_vehicle_id_fkey FOREIGN KEY (vehicle_id) REFERENCES fulfillment.registered_vehicles(id);

ALTER TABLE ONLY fulfillment.vehicle_registry_reviewers
    ADD CONSTRAINT vehicle_registry_reviewers_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_registry_selections
    ADD CONSTRAINT vehicle_registry_selections_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.vehicle_registry_selections
    ADD CONSTRAINT vehicle_registry_selections_vehicle_id_fkey FOREIGN KEY (vehicle_id) REFERENCES fulfillment.registered_vehicles(id);

ALTER TABLE ONLY fulfillment.vehicle_safety_holds
    ADD CONSTRAINT vehicle_safety_holds_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captain_vehicles(captain_person_id);

ALTER TABLE ONLY fulfillment.vehicle_safety_holds
    ADD CONSTRAINT vehicle_safety_holds_placed_by_operator_id_fkey FOREIGN KEY (placed_by_operator_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_safety_holds
    ADD CONSTRAINT vehicle_safety_holds_released_by_operator_id_fkey FOREIGN KEY (released_by_operator_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_safety_officers
    ADD CONSTRAINT vehicle_safety_officers_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_service_policies
    ADD CONSTRAINT vehicle_service_policies_published_by_fkey FOREIGN KEY (published_by) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_service_policies
    ADD CONSTRAINT vehicle_service_policies_service_fkey FOREIGN KEY (service) REFERENCES fulfillment.vehicle_service_policy_heads(service);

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

ALTER TABLE ONLY mobility.rides
    ADD CONSTRAINT rides_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY mobility.rides
    ADD CONSTRAINT rides_customer_person_id_fkey FOREIGN KEY (customer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY mobility.rides
    ADD CONSTRAINT rides_reservation_id_fkey FOREIGN KEY (reservation_id) REFERENCES fulfillment.vehicle_assignment_reservations(id);
