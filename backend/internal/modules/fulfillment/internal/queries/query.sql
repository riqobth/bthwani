-- name: CaptainTasks :many
SELECT order_id, store_id, stage, revision, coalesce(handoff_code, '')::text AS handoff_code, offer_seconds, delivery_source,
       delivery_service_area_id, delivery_city_name, delivery_service_area_name,
       coalesce(delivery_address, '')::text AS delivery_address,
       coalesce(recipient_name, '')::text AS recipient_name,
       coalesce(pickup_store_name, '')::text AS pickup_store_name,
       coalesce(pickup_city, '')::text AS pickup_city,
       coalesce(pickup_address, '')::text AS pickup_address,
       delivery_window_start, delivery_window_end,
       coalesce(custody_return_available,false)::boolean AS custody_return_available,
       targeted, vehicle_binding::jsonb AS vehicle_binding, assigned_vehicle::jsonb AS assigned_vehicle, CASE WHEN delivery_latitude IS NOT NULL AND delivery_longitude IS NOT NULL
         THEN jsonb_build_object('latitude',delivery_latitude,'longitude',delivery_longitude) END::jsonb AS delivery_pin, finance.captain_order_cash_due($1,order_id)::jsonb AS cash_due, coalesce(commerce.captain_on_way_request($1,order_id),'')::text AS on_the_way_request
FROM fulfillment.captain_board
WHERE provider_subject = $1 AND stage IN ('offered','assigned','authorized','picked_up') ORDER BY order_id;

-- name: DeliveryAction :one
SELECT fulfillment.act(sqlc.arg(subject)::uuid, sqlc.arg(target_order)::bigint,
 sqlc.arg(expected)::bigint, sqlc.arg(action)::text, sqlc.arg(proof)::text)::bigint AS revision;

-- name: CaptainAvailability :one
SELECT availability_revision, remaining_seconds, service, requested_service FROM fulfillment.captain_availability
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

-- name: SubmitVehicleInspection :one
SELECT fulfillment.submit_vehicle_inspection(
    sqlc.arg(subject)::uuid, sqlc.arg(request_id)::uuid, sqlc.arg(vehicle_id)::bigint, sqlc.arg(vehicle_revision)::bigint,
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
 sqlc.arg(vehicle_id)::bigint,sqlc.arg(vehicle_revision)::bigint,sqlc.arg(fuel)::text,sqlc.arg(volume)::bigint,sqlc.arg(odometer)::bigint,
 sqlc.arg(fueled_on)::date,sqlc.arg(reference)::text)::jsonb AS record;

-- name: VehicleFuelPage :one
SELECT fulfillment.vehicle_fuel_page(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint)::jsonb AS records;

-- name: CaptainMaintenanceReminder :one
SELECT fulfillment.captain_maintenance_reminder(sqlc.arg(subject)::uuid,sqlc.arg(write_reminder)::boolean,
 sqlc.narg(expected_revision)::bigint,sqlc.narg(next_due)::date)::jsonb AS reminder;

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

-- name: ListOperatorPeakDispatchCandidates :one
SELECT fulfillment.list_operator_peak_dispatch_candidates(
    sqlc.arg(subject)::uuid, sqlc.arg(target_order)::bigint
)::jsonb AS result;

-- name: AssignOperatorPeakDelivery :one
SELECT fulfillment.operator_assign_peak_delivery(
    sqlc.arg(subject)::uuid, sqlc.arg(target_order)::bigint, sqlc.arg(expected)::bigint,
    sqlc.arg(target_captain)::bigint, sqlc.arg(reason)::text
)::jsonb AS result;

-- name: RecordCaptainHeartbeat :one
SELECT fulfillment.record_captain_heartbeat(
    sqlc.arg(subject)::uuid, sqlc.arg(latitude)::double precision, sqlc.arg(longitude)::double precision
)::jsonb AS result;

-- name: GetCaptainFreshnessStatus :one
SELECT fulfillment.get_captain_freshness_status(
    sqlc.arg(subject)::uuid, sqlc.arg(threshold_minutes)::integer
)::jsonb AS result;

-- name: EvaluateStaleCaptains :one
SELECT fulfillment.evaluate_stale_captains(
    sqlc.narg(subject)::uuid, sqlc.arg(threshold_minutes)::integer
)::jsonb AS result;

-- name: ListStaleCaptains :one
SELECT fulfillment.list_stale_captains(
    sqlc.arg(subject)::uuid, sqlc.arg(threshold_minutes)::integer
)::jsonb AS result;

-- name: ScheduleCaptainShift :one
SELECT fulfillment.schedule_captain_shift(
    sqlc.arg(subject)::uuid,
    sqlc.arg(captain_id)::bigint,
    sqlc.arg(starts_at)::timestamptz,
    sqlc.arg(ends_at)::timestamptz,
    sqlc.narg(note)::text
)::jsonb AS result;

-- name: ListCaptainShifts :one
SELECT fulfillment.list_captain_shifts(
    sqlc.arg(subject)::uuid,
    sqlc.narg(captain_id)::bigint,
    sqlc.arg(limit_count)::integer
)::jsonb AS result;

-- name: ListMyCaptainShifts :one
SELECT fulfillment.list_my_captain_shifts(
    sqlc.arg(subject)::uuid,
    sqlc.arg(limit_count)::integer
)::jsonb AS result;

-- name: TransitionCaptainShift :one
SELECT fulfillment.transition_captain_shift(
    sqlc.arg(subject)::uuid,
    sqlc.arg(shift_id)::bigint,
    sqlc.arg(expected_revision)::integer,
    sqlc.arg(action)::text
)::jsonb AS result;

-- name: GetDispatchRadiusState :one
SELECT fulfillment.get_dispatch_radius_state(
    sqlc.arg(subject)::uuid,
    sqlc.arg(order_id)::bigint
)::jsonb AS result;

-- name: ExpandDispatchRadius :one
SELECT fulfillment.expand_dispatch_radius(
    sqlc.arg(subject)::uuid,
    sqlc.arg(order_id)::bigint,
    sqlc.arg(origin_lat)::double precision,
    sqlc.arg(origin_lng)::double precision,
    sqlc.arg(base_radius_meters)::integer,
    sqlc.arg(step_meters)::integer,
    sqlc.arg(max_radius_meters)::integer
)::jsonb AS result;

-- name: QuoteExternalDelivery :one
SELECT fulfillment.quote_external_delivery(
    sqlc.arg(subject)::uuid,
    sqlc.arg(request_id)::uuid,
    sqlc.arg(store_id)::bigint,
    sqlc.arg(pickup_store_name)::text,
    sqlc.arg(pickup_city)::text,
    sqlc.arg(pickup_address)::text,
    sqlc.arg(recipient_name)::text,
    sqlc.arg(recipient_phone)::text,
    sqlc.arg(dropoff_address)::text,
    sqlc.narg(dropoff_lat)::double precision,
    sqlc.narg(dropoff_lng)::double precision,
    sqlc.arg(distance_meters)::integer,
    sqlc.arg(currency)::text
)::jsonb AS result;

-- name: ConfirmExternalDelivery :one
SELECT fulfillment.confirm_external_delivery(
    sqlc.arg(subject)::uuid,
    sqlc.arg(id)::bigint,
    sqlc.arg(store_id)::bigint,
    sqlc.arg(expected_revision)::bigint,
    sqlc.arg(consent_confirmed)::boolean
)::jsonb AS result;

-- name: CancelExternalDelivery :one
SELECT fulfillment.cancel_external_delivery(
    sqlc.arg(subject)::uuid,
    sqlc.arg(id)::bigint,
    sqlc.arg(store_id)::bigint,
    sqlc.arg(expected_revision)::bigint,
    sqlc.narg(reason)::text
)::jsonb AS result;

-- name: ReadExternalDelivery :one
SELECT fulfillment.read_external_delivery(
    sqlc.arg(subject)::uuid,
    sqlc.arg(id)::bigint,
    sqlc.arg(store_id)::bigint
)::jsonb AS result;

-- name: RequestCaptainService :one
SELECT fulfillment.request_captain_service(sqlc.arg(subject)::uuid,sqlc.arg(service)::text)::jsonb AS result;
