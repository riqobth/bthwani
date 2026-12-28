-- name: CreateCredential :one
SELECT developer.create_credential(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_owner_scope)::text,
    sqlc.arg(target_key_prefix)::text,
    sqlc.arg(target_secret_hash)::text,
    sqlc.arg(target_scopes)::text[],
    sqlc.narg(target_expires_at)::timestamptz
)::bigint AS id;

-- name: RevokeCredential :one
SELECT developer.revoke_credential(
    sqlc.arg(subject)::uuid,
    sqlc.arg(credential_id)::bigint,
    sqlc.arg(expected_revision)::bigint
)::bigint AS next_revision;

-- name: CreateWebhookEndpoint :one
SELECT developer.create_webhook_endpoint(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_owner_scope)::text,
    sqlc.arg(target_url)::text,
    sqlc.arg(target_events)::text[],
    sqlc.arg(target_signing_secret_hash)::text
)::bigint AS id;

-- name: ListCredentials :many
SELECT to_jsonb(q)::jsonb AS row_json
FROM developer.list_credentials(
    sqlc.arg(subject)::uuid,
    sqlc.narg(target_scope)::text
) AS q;

-- name: ListRedactedDeliveries :many
SELECT to_jsonb(q)::jsonb AS row_json
FROM developer.list_redacted_deliveries(
    sqlc.arg(subject)::uuid,
    sqlc.narg(target_endpoint)::bigint,
    sqlc.narg(before_id)::bigint
) AS q;
