-- name: RequestRide :one
SELECT mobility.request_ride(
    sqlc.arg(subject)::uuid,
    sqlc.arg(pickup_area_id)::bigint,
    sqlc.arg(pickup_address)::text,
    sqlc.arg(dropoff_area_id)::bigint,
    sqlc.arg(dropoff_address)::text,
    sqlc.arg(vehicle_class)::text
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

-- name: OperatorListRides :one
SELECT mobility.operator_list_rides()::jsonb AS rides;
