-- name: CaptainTransitionParcelWithVehicle :one
SELECT logistics.captain_transition_parcel_with_vehicle(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_id)::bigint,
    sqlc.arg(expected_revision)::bigint,
    sqlc.arg(action)::text,
    sqlc.narg(vehicle_id)::bigint,
    sqlc.narg(selection_revision)::bigint,
    sqlc.narg(identity_revision)::bigint
)::jsonb AS parcel;
