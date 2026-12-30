-- name: RequestRide :one
SELECT mobility.request_ride(
    sqlc.arg(subject)::uuid,
    sqlc.arg(pickup_area_id)::bigint,
    sqlc.arg(pickup_address)::text,
    sqlc.arg(dropoff_area_id)::bigint,
    sqlc.arg(dropoff_address)::text,
    sqlc.arg(vehicle_class)::text,
    sqlc.arg(request_id)::uuid,
    sqlc.narg(pickup_access_note)::text,
    sqlc.narg(pickup_latitude)::double precision,
    sqlc.narg(pickup_longitude)::double precision,
    sqlc.narg(dropoff_access_note)::text,
    sqlc.narg(dropoff_latitude)::double precision,
    sqlc.narg(dropoff_longitude)::double precision,
    sqlc.narg(intermediate_area_id)::bigint,
    sqlc.narg(intermediate_address)::text,
    sqlc.narg(intermediate_access_note)::text,
    sqlc.narg(intermediate_latitude)::double precision,
    sqlc.narg(intermediate_longitude)::double precision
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

-- name: GetRideSubmission :one
SELECT mobility.get_ride_submission(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid)::jsonb AS ride;

-- name: CustomerRideHistory :one
SELECT mobility.customer_ride_history(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint,sqlc.narg(exact_id)::bigint)::jsonb AS page;

-- name: RateCustomerRide :one
SELECT mobility.rate_customer_ride(sqlc.arg(subject)::uuid,sqlc.arg(target_id)::bigint,
 sqlc.arg(score)::bigint)::jsonb AS ride;

-- name: EstimateRideFare :one
SELECT mobility.estimate_ride_fare_route(
    sqlc.arg(pickup_lat)::double precision,
    sqlc.arg(pickup_lng)::double precision,
    sqlc.arg(dropoff_lat)::double precision,
    sqlc.arg(dropoff_lng)::double precision,
    sqlc.narg(intermediate_lat)::double precision,
    sqlc.narg(intermediate_lng)::double precision,
    sqlc.arg(vehicle_class)::text
)::jsonb AS result;

-- name: ListCustomerRideOffers :one
SELECT mobility.customer_ride_offers(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: SetCustomerRideAutoFare :one
SELECT mobility.set_ride_auto_ceiling(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(expected)::bigint,sqlc.narg(ceiling)::bigint)::jsonb AS result;

-- name: SelectCustomerRideOffer :one
SELECT mobility.select_ride_offer(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(expected)::bigint,sqlc.arg(offer)::bigint)::jsonb AS result;

-- name: SubmitCaptainRideOffer :one
SELECT mobility.submit_ride_offer(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(expected)::bigint,
 sqlc.arg(amount)::bigint,sqlc.narg(vehicle)::bigint,sqlc.narg(selection)::bigint,sqlc.narg(identity_rev)::bigint)::jsonb AS result;

-- name: ReadCustomerRideTracking :one
SELECT mobility.read_ride_tracking(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb;

-- name: ChangeCustomerRideTracking :one
SELECT mobility.change_ride_tracking_route(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(expected)::bigint,
 sqlc.narg(hash)::text,sqlc.narg(reviewed_revision)::bigint,sqlc.narg(pickup)::text,sqlc.narg(dropoff)::text,sqlc.narg(intermediate)::text)::jsonb;

-- name: ReadPublicRideTracking :one
SELECT mobility.public_ride_tracking(sqlc.arg(hash)::text)::jsonb;

-- name: ListCustomerRideOffersWithBasis :one
SELECT mobility.customer_ride_offers_with_basis(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: ReadRideDestinationChange :one
SELECT mobility.read_destination_change(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.narg(change_id)::uuid)::jsonb AS result;

-- name: ReadOperatorRideDestinationChange :one
SELECT mobility.operator_read_destination_change(sqlc.arg(target)::bigint,sqlc.narg(change_id)::uuid)::jsonb AS result;

-- name: ChangeRideDestination :one
SELECT mobility.change_ride_destination(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(change_id)::uuid,
 sqlc.arg(action)::text,sqlc.narg(command_key)::uuid,sqlc.arg(expected)::bigint,sqlc.narg(area)::bigint,
 sqlc.narg(address)::text,sqlc.narg(note)::text,sqlc.narg(lat)::double precision,sqlc.narg(lng)::double precision,
 sqlc.narg(amount)::bigint)::jsonb AS result;
