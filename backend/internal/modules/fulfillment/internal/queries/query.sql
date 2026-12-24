-- name: CaptainTasks :many
SELECT order_id, store_id, stage, revision, handoff_code, offer_seconds, delivery_source,
       delivery_service_area_id, delivery_city_name, delivery_service_area_name,
       coalesce(delivery_address, '')::text AS delivery_address,
       coalesce(recipient_name, '')::text AS recipient_name,
       coalesce(pickup_store_name, '')::text AS pickup_store_name,
       coalesce(pickup_city, '')::text AS pickup_city,
       coalesce(pickup_address, '')::text AS pickup_address,
       targeted, CASE WHEN delivery_latitude IS NOT NULL AND delivery_longitude IS NOT NULL
         THEN jsonb_build_object('latitude',delivery_latitude,'longitude',delivery_longitude) END::jsonb AS delivery_pin
FROM fulfillment.captain_board
WHERE provider_subject = $1 ORDER BY order_id;

-- name: DeliveryAction :one
SELECT fulfillment.act(sqlc.arg(subject)::uuid, sqlc.arg(target_order)::bigint,
 sqlc.arg(expected)::bigint, sqlc.arg(action)::text, sqlc.arg(proof)::text)::bigint AS revision;

-- name: CaptainAvailability :one
SELECT availability_revision, remaining_seconds FROM fulfillment.captain_availability
WHERE provider_subject = $1;

-- name: SetCaptainAvailability :one
SELECT fulfillment.set_availability(sqlc.arg(subject)::uuid, sqlc.arg(expected)::bigint,
 sqlc.arg(duration_minutes)::integer)::bigint AS revision;

-- name: ListStoreCaptains :many
SELECT person_id, active, captain_active
FROM fulfillment.store_captains
WHERE provider_subject = $1 AND store_id = $2
ORDER BY person_id;

-- name: GetStoreCaptain :one
SELECT person_id, active, captain_active
FROM fulfillment.store_captains
WHERE provider_subject = $1 AND store_id = $2 AND person_id = $3;

-- name: SetStoreCaptain :one
SELECT fulfillment.set_store_captain(sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint,
 sqlc.arg(target_captain)::bigint, sqlc.arg(is_active)::boolean)::bigint AS person_id;

-- name: WriteLiveLocation :one
SELECT fulfillment.write_live_location(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(session_key)::uuid,
 sqlc.arg(latitude)::double precision,sqlc.arg(longitude)::double precision)::integer AS status;

-- name: ReadLiveLocation :one
SELECT to_jsonb(q)::jsonb AS location FROM fulfillment.read_live_location(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint) AS q;

-- name: ClearLiveLocation :one
SELECT fulfillment.clear_live_location(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::integer AS status;

-- name: StartLiveLocation :one
SELECT fulfillment.start_live_location(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(session_key)::uuid)::integer AS status;

-- name: ClearLiveLocationSession :one
SELECT fulfillment.clear_live_location_session(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(session_key)::uuid)::integer AS status;

-- name: CaptainMissionHistory :many
SELECT order_id,store_id,completed_at FROM fulfillment.captain_completed_missions
WHERE provider_subject=sqlc.arg(subject)::uuid
  AND (sqlc.narg(before)::bigint IS NULL OR order_id<sqlc.narg(before)::bigint)
ORDER BY order_id DESC LIMIT 21;

-- name: GetCaptainVehicle :one
SELECT fulfillment.get_captain_vehicle(sqlc.arg(subject)::uuid)::jsonb AS vehicle;

-- name: UpsertCaptainVehicle :one
SELECT fulfillment.upsert_captain_vehicle(
    sqlc.arg(subject)::uuid,
    sqlc.arg(vehicle_type)::text,
    sqlc.arg(plate_number)::text,
    sqlc.arg(make_model)::text,
    sqlc.arg(color)::text,
    sqlc.arg(expected_revision)::bigint
)::jsonb AS vehicle;

-- name: OperatorListVehicles :one
SELECT fulfillment.operator_list_vehicles()::jsonb AS vehicles;

-- name: OperatorReviewVehicle :one
SELECT fulfillment.operator_review_vehicle(
    sqlc.arg(target_captain)::bigint,
    sqlc.arg(expected_revision)::bigint,
    sqlc.arg(next_state)::text,
    sqlc.arg(note)::text
)::jsonb AS vehicle;

-- name: ListCaptainVehicleDocuments :one
SELECT fulfillment.list_captain_vehicle_documents(sqlc.arg(subject)::uuid)::jsonb AS documents;

-- name: UpsertCaptainVehicleDocument :one
SELECT fulfillment.upsert_captain_vehicle_document(
    sqlc.arg(subject)::uuid,
    sqlc.arg(doc_type)::text,
    sqlc.arg(document_number)::text,
    sqlc.narg(expires_on)::date,
    sqlc.arg(expected_revision)::bigint
)::jsonb AS document;

-- name: OperatorListVehicleDocuments :one
SELECT fulfillment.operator_list_vehicle_documents()::jsonb AS documents;

-- name: OperatorReviewVehicleDocument :one
SELECT fulfillment.operator_review_vehicle_document(
    sqlc.arg(target_captain)::bigint,
    sqlc.arg(doc_type)::text,
    sqlc.arg(expected_revision)::bigint,
    sqlc.arg(next_state)::text,
    sqlc.arg(note)::text
)::jsonb AS document;

-- name: OperatorVehicleDocumentContexts :one
SELECT fulfillment.operator_vehicle_document_contexts()::jsonb AS contexts;

-- name: SubmitVehicleInspection :one
SELECT fulfillment.submit_vehicle_inspection(
    sqlc.arg(subject)::uuid, sqlc.arg(request_id)::uuid, sqlc.arg(vehicle_revision)::bigint,
    sqlc.arg(findings)::text, sqlc.arg(notes)::text
)::jsonb AS report;

-- name: CaptainVehicleInspections :one
SELECT fulfillment.captain_vehicle_inspections(sqlc.arg(subject)::uuid)::jsonb AS reports;

-- name: OperatorVehicleInspections :one
SELECT fulfillment.operator_vehicle_inspections()::jsonb AS reports;

-- name: CaptainVehicleInspectionsBefore :one
SELECT fulfillment.captain_vehicle_inspections_before(sqlc.arg(subject)::uuid,sqlc.arg(before_id)::bigint)::jsonb AS reports;

-- name: OperatorVehicleInspectionsBefore :one
SELECT fulfillment.operator_vehicle_inspections_before(sqlc.arg(subject)::uuid,sqlc.arg(before_id)::bigint)::jsonb AS reports;

-- name: RecordVehicleFuel :one
SELECT fulfillment.record_vehicle_fuel(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,sqlc.arg(captain)::bigint,
 sqlc.arg(vehicle_revision)::bigint,sqlc.arg(fuel)::text,sqlc.arg(volume)::bigint,sqlc.arg(odometer)::bigint,
 sqlc.arg(fueled_on)::date,sqlc.arg(reference)::text)::jsonb AS record;

-- name: VehicleFuelPage :one
SELECT fulfillment.vehicle_fuel_page(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint)::jsonb AS records;

-- name: CaptainMaintenanceReminder :one
SELECT fulfillment.captain_maintenance_reminder(sqlc.arg(subject)::uuid,sqlc.arg(write_reminder)::boolean,
 sqlc.narg(expected_revision)::bigint,sqlc.narg(next_due)::date)::jsonb AS reminder;

-- name: CaptainVehicleSafetyHolds :one
SELECT fulfillment.captain_vehicle_safety_holds(sqlc.arg(subject)::uuid)::jsonb AS holds;

-- name: OperatorVehicleSafetyHolds :one
SELECT fulfillment.operator_vehicle_safety_holds(sqlc.arg(subject)::uuid, sqlc.narg(captain)::bigint)::jsonb AS holds;

-- name: PlaceVehicleSafetyHold :one
SELECT fulfillment.place_vehicle_safety_hold(
    sqlc.arg(subject)::uuid, sqlc.arg(request_id)::uuid, sqlc.arg(captain)::bigint,
    sqlc.arg(expected_revision)::bigint, sqlc.arg(reason)::text, sqlc.arg(return_conditions)::text
)::jsonb AS hold;

-- name: ReleaseVehicleSafetyHold :one
SELECT fulfillment.release_vehicle_safety_hold(
    sqlc.arg(subject)::uuid, sqlc.arg(request_id)::uuid, sqlc.arg(hold_id)::bigint,
    sqlc.arg(expected_revision)::bigint, sqlc.arg(release_note)::text
)::jsonb AS hold;

-- name: ListStoreBthwaniCandidates :one
SELECT fulfillment.list_store_bthwani_candidates(sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint)::jsonb AS candidates;

-- name: OfferToBthwaniCaptain :one
SELECT fulfillment.offer_to_bthwani_captain(
    sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint, sqlc.arg(target_order)::bigint,
    sqlc.arg(expected)::bigint, sqlc.arg(selected_captain)::bigint
)::bigint AS revision;

-- name: ReofferAutomatic :one
SELECT fulfillment.reoffer_automatic(
    sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint, sqlc.arg(target_order)::bigint,
    sqlc.arg(expected)::bigint
)::bigint AS revision;

-- name: RecordDeliveryArrival :one
SELECT fulfillment.record_arrival(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(challenge)::uuid,
 sqlc.arg(latitude)::double precision,sqlc.arg(longitude)::double precision)::jsonb AS result;

-- name: ReadDeliveryArrival :one
SELECT fulfillment.read_arrival(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(actor)::text)::jsonb AS result;

-- name: AcknowledgeDeliveryArrival :one
SELECT fulfillment.acknowledge_arrival(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: ResolveDeliveryArrival :one
SELECT fulfillment.resolve_arrival(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(explanation)::text)::jsonb AS result;

-- name: ListDeliveryArrivalEscalations :one
SELECT fulfillment.arrival_queue(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: BeginDeliveryArrival :one
SELECT fulfillment.begin_arrival(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: ListRegisteredVehicles :one
SELECT fulfillment.list_registered_vehicles(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: RegisterVehicle :one
SELECT fulfillment.register_vehicle(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(vehicle_type)::text,sqlc.arg(plate)::text,sqlc.arg(model)::text,sqlc.arg(color)::text)::jsonb AS result;

-- name: UpdateRegisteredVehicle :one
SELECT fulfillment.update_registered_vehicle(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(vehicle_id)::bigint,sqlc.arg(expected_revision)::bigint,sqlc.arg(vehicle_type)::text,
 sqlc.arg(plate)::text,sqlc.arg(model)::text,sqlc.arg(color)::text)::jsonb AS result;

-- name: SelectRegisteredVehicle :one
SELECT fulfillment.select_registered_vehicle(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(vehicle_id)::bigint,sqlc.arg(expected_selection_revision)::bigint)::jsonb AS result;

-- name: ListVehicleRegistryReviews :one
SELECT fulfillment.list_vehicle_registry_reviews(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: ListVehicleIdentityAuthorities :one
SELECT fulfillment.list_vehicle_identity_authorities(sqlc.arg(subject)::uuid)::jsonb AS result;

-- name: ReviewRegisteredVehicle :one
SELECT fulfillment.review_registered_vehicle(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(vehicle_id)::bigint,sqlc.arg(expected_revision)::bigint,sqlc.arg(decision)::text,
 sqlc.arg(note)::text,sqlc.narg(identity_namespace)::text,sqlc.narg(identity_reference)::text,
 sqlc.narg(canonical_vehicle_id)::bigint)::jsonb AS result;

-- name: GetCaptainVehicleAssignmentContext :one
SELECT fulfillment.get_captain_vehicle_assignment_context(sqlc.arg(subject)::uuid)::jsonb AS result;

-- name: ListCaptainAssignmentDocuments :one
SELECT fulfillment.list_captain_assignment_documents(sqlc.arg(subject)::uuid,sqlc.narg(vehicle_id)::bigint,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: SubmitCaptainAssignmentDocument :one
SELECT fulfillment.submit_captain_assignment_document(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.narg(vehicle_id)::bigint,sqlc.narg(identity_revision)::bigint,sqlc.arg(doc_type)::text,
 sqlc.arg(doc_number)::text,sqlc.narg(expires_on)::date,sqlc.arg(expected_revision)::bigint)::jsonb AS result;

-- name: ListCaptainRegisteredVehicleHolds :one
SELECT fulfillment.list_captain_registered_vehicle_holds(sqlc.arg(subject)::uuid,sqlc.arg(vehicle_id)::bigint,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: ListOperatorAssignmentDocuments :one
SELECT fulfillment.list_operator_assignment_documents(sqlc.arg(subject)::uuid,sqlc.narg(captain_id)::bigint,sqlc.narg(vehicle_id)::bigint,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: ReviewAssignmentDocument :one
SELECT fulfillment.review_assignment_document(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(doc_id)::bigint,sqlc.arg(expected_revision)::bigint,sqlc.arg(decision)::text,sqlc.narg(note)::text)::jsonb AS result;

-- name: PlaceRegisteredVehicleHold :one
SELECT fulfillment.place_registered_vehicle_hold(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(vehicle_id)::bigint,sqlc.arg(identity_revision)::bigint,sqlc.arg(reason)::text,sqlc.arg(return_conditions)::text)::jsonb AS result;

-- name: ListOperatorRegisteredVehicleHolds :one
SELECT fulfillment.list_operator_registered_vehicle_holds(sqlc.arg(subject)::uuid,sqlc.arg(vehicle_id)::bigint,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: ReleaseRegisteredVehicleHold :one
SELECT fulfillment.release_registered_vehicle_hold(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(hold_id)::bigint,sqlc.arg(expected_revision)::bigint,sqlc.arg(note)::text)::jsonb AS result;

-- name: ReconcileLegacyVehicleHold :one
SELECT fulfillment.reconcile_legacy_vehicle_hold(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(hold_id)::bigint,sqlc.arg(vehicle_id)::bigint,sqlc.arg(identity_revision)::bigint,sqlc.arg(note)::text)::jsonb AS result;

-- name: GetCaptainVehicleServicePolicy :one
SELECT fulfillment.get_captain_vehicle_service_policy(sqlc.arg(subject)::uuid,sqlc.arg(service_name)::text)::jsonb AS result;

-- name: GetOperatorVehicleServicePolicy :one
SELECT fulfillment.get_operator_vehicle_service_policy(sqlc.arg(subject)::uuid,sqlc.arg(service_name)::text)::jsonb AS result;

-- name: PublishVehicleServicePolicy :one
SELECT fulfillment.publish_vehicle_service_policy(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(service_name)::text,sqlc.arg(expected_version)::bigint,sqlc.arg(rules)::jsonb)::jsonb AS result;

-- name: GetVehicleAssignmentActivation :one
SELECT fulfillment.get_vehicle_assignment_activation(sqlc.arg(subject)::uuid)::jsonb AS result;

-- name: ActivateVehicleAssignment :one
SELECT fulfillment.activate_vehicle_assignment(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,sqlc.arg(expected_revision)::bigint)::jsonb AS result;

-- name: DeliveryActionWithVehicle :one
SELECT fulfillment.transition_with_vehicle(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.arg(expected)::bigint,sqlc.arg(action)::text,NULL::bigint,
 sqlc.arg(vehicle_id)::bigint,sqlc.arg(selection_revision)::bigint,sqlc.arg(identity_revision)::bigint)::bigint AS revision;
