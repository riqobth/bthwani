-- name: RequestRide :one
SELECT mobility.request_ride(
    sqlc.arg(subject)::uuid,
    sqlc.arg(pickup_area_id)::bigint,
    sqlc.arg(pickup_address)::text,
    sqlc.arg(dropoff_area_id)::bigint,
    sqlc.arg(dropoff_address)::text,
    sqlc.arg(vehicle_class)::text,
    sqlc.narg(request_id)::uuid,
    sqlc.narg(pickup_access_note)::text,
    sqlc.narg(pickup_latitude)::double precision,
    sqlc.narg(pickup_longitude)::double precision,
    sqlc.narg(dropoff_access_note)::text,
    sqlc.narg(dropoff_latitude)::double precision,
    sqlc.narg(dropoff_longitude)::double precision
)::jsonb AS ride;

-- name: ListCustomerRides :one
SELECT mobility.list_customer_rides(sqlc.arg(subject)::uuid)::jsonb AS rides;

-- name: CancelCustomerRide :one
SELECT mobility.cancel_customer_ride(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_id)::bigint,
    sqlc.arg(expected_revision)::bigint
)::jsonb AS ride;

-- name: CaptainListRides :one
SELECT mobility.captain_list_rides(sqlc.arg(subject)::uuid)::jsonb AS rides;

-- name: CaptainTransitionRide :one
SELECT mobility.captain_transition_ride(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_id)::bigint,
    sqlc.arg(expected_revision)::bigint,
    sqlc.arg(action)::text
)::jsonb AS ride;

-- name: CaptainTransitionRideWithVehicle :one
SELECT mobility.captain_transition_ride_with_vehicle(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_id)::bigint,
    sqlc.arg(expected_revision)::bigint,
    sqlc.arg(action)::text,
    sqlc.narg(vehicle_id)::bigint,
    sqlc.narg(selection_revision)::bigint,
    sqlc.narg(identity_revision)::bigint
)::jsonb AS ride;

-- name: OperatorListRides :one
SELECT mobility.operator_list_rides()::jsonb AS rides;

-- name: GetRideSubmission :one
SELECT mobility.get_ride_submission(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid)::jsonb AS ride;

-- name: CustomerRideHistory :one
SELECT mobility.customer_ride_history(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint,sqlc.narg(exact_id)::bigint)::jsonb AS page;

-- name: QuoteOperatorRide :one
SELECT mobility.operator_quote_ride(sqlc.arg(target_id)::bigint,sqlc.arg(expected_revision)::bigint,
 sqlc.arg(amount)::bigint,sqlc.arg(currency)::text)::jsonb AS ride;

-- name: ApproveCustomerRideFare :one
SELECT mobility.approve_customer_ride_fare(sqlc.arg(subject)::uuid,sqlc.arg(target_id)::bigint,
 sqlc.arg(expected_revision)::bigint)::jsonb AS ride;

-- name: RateCustomerRide :one
SELECT mobility.rate_customer_ride(sqlc.arg(subject)::uuid,sqlc.arg(target_id)::bigint,
 sqlc.arg(score)::bigint)::jsonb AS ride;
