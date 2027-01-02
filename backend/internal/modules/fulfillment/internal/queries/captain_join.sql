-- name: SubmitCaptainJoinRequest :one
SELECT fulfillment.submit_captain_join_with_service(
    sqlc.arg(request_id)::uuid,
    sqlc.arg(full_name)::text,
    sqlc.arg(phone)::text,
    sqlc.arg(city)::text,
    sqlc.arg(vehicle_type)::text,
    sqlc.narg(experience_note)::text,
    sqlc.arg(purpose_acknowledged)::boolean, sqlc.arg(service)::text
)::jsonb AS result;

-- name: ListCaptainJoinRequests :one
SELECT fulfillment.list_captain_join_requests(
    sqlc.arg(subject)::uuid,
    sqlc.narg(status)::text,
    sqlc.arg(limit_count)::integer
)::jsonb AS result;

-- name: RecordCaptainJoinContactAttempt :one
SELECT fulfillment.record_captain_join_contact_attempt(
    sqlc.arg(subject)::uuid,
    sqlc.arg(join_request_id)::bigint,
    sqlc.arg(expected_revision)::integer,
    sqlc.arg(channel)::text,
    sqlc.arg(outcome)::text,
    sqlc.narg(note)::text
)::jsonb AS result;

-- name: DecideCaptainJoinRequest :one
SELECT fulfillment.decide_captain_join_request(
    sqlc.arg(subject)::uuid,
    sqlc.arg(join_request_id)::bigint,
    sqlc.arg(expected_revision)::integer,
    sqlc.arg(decision)::text,
    sqlc.narg(note)::text
)::jsonb AS result;
