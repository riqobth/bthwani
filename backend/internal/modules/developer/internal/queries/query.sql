-- name: RevokeCredential :one
SELECT developer.revoke_credential(
    sqlc.arg(subject)::uuid,
    sqlc.arg(credential_id)::bigint,
    sqlc.arg(expected_revision)::bigint
)::bigint AS next_revision;

-- name: ListWebhookEndpoints :many
SELECT to_jsonb(q)::jsonb AS row_json
FROM developer.webhook_page(
    sqlc.arg(subject)::uuid,
    sqlc.narg(target_scope)::text,
    sqlc.narg(before_id)::bigint
) AS q;

-- name: RevokeWebhookEndpoint :one
SELECT developer.revoke_webhook_endpoint(
    sqlc.arg(subject)::uuid,
    sqlc.arg(endpoint_id)::bigint,
    sqlc.arg(expected_revision)::bigint
)::bigint AS next_revision;

-- name: LookupAPICredential :one
SELECT to_jsonb(q)::jsonb AS row_json
FROM developer.lookup_api_credential(
    sqlc.arg(target_key_prefix)::text
) AS q;

-- name: EnqueueWebhookDelivery :one
SELECT developer.enqueue_webhook_delivery(
    sqlc.arg(target_owner_scope)::text,
    sqlc.arg(target_event_id)::text,
    sqlc.arg(target_event_type)::text,
    sqlc.arg(target_payload)::jsonb
)::integer AS inserted_count;

-- name: ClaimPendingWebhookDeliveries :many
SELECT to_jsonb(q)::jsonb AS row_json
FROM developer.claim_pending_webhook_deliveries(
    sqlc.arg(claim_id)::uuid,
    sqlc.arg(batch_limit)::integer,
    sqlc.arg(lease_seconds)::integer
) AS q;

-- name: RecordWebhookDeliveryResult :exec
SELECT developer.record_webhook_delivery_result(
    sqlc.arg(delivery_id)::bigint,
    sqlc.arg(expected_claim)::uuid,
    sqlc.arg(new_status)::text,
    sqlc.narg(new_http_status)::integer,
    sqlc.narg(new_diagnostic_code)::text,
    sqlc.narg(next_attempt_at)::timestamptz
);

-- name: ListCredentials :many
SELECT to_jsonb(q)::jsonb AS row_json
FROM developer.credential_page(
    sqlc.arg(subject)::uuid,
    sqlc.narg(target_scope)::text,
    sqlc.narg(before_id)::bigint,
    sqlc.narg(target_id)::bigint
) AS q;

-- name: ListRedactedDeliveries :many
SELECT to_jsonb(q)::jsonb AS row_json
FROM developer.list_redacted_deliveries(
    sqlc.arg(subject)::uuid,
    sqlc.narg(target_endpoint)::bigint,
    sqlc.narg(before_id)::bigint
) AS q;

-- name: RotateCredential :one
SELECT developer.rotate_credential(
    sqlc.arg(subject)::uuid,
    sqlc.arg(credential_id)::bigint,
    sqlc.arg(expected_revision)::bigint,
    sqlc.arg(new_prefix)::text,
    sqlc.arg(new_hash)::text
)::jsonb AS result;

-- name: WebhookDispatchAllowed :one
SELECT developer.webhook_dispatch_allowed(
    sqlc.arg(delivery_id)::bigint, sqlc.arg(expected_claim)::uuid
)::boolean AS allowed;

-- name: CreateCredentialRequest :one
SELECT developer.create_credential_request(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(owner_scope)::text,sqlc.arg(new_prefix)::text,sqlc.arg(new_hash)::text,
 sqlc.arg(scopes)::text[],sqlc.narg(expires_at)::timestamptz)::bigint AS id;

-- name: CreateWebhookRequest :one
SELECT developer.create_webhook_request(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(owner_scope)::text,sqlc.arg(destination_url)::text,sqlc.arg(events)::text[],
 sqlc.arg(secret_hash)::text,sqlc.arg(secret_ciphertext)::text)::bigint AS id;

-- name: ResolveManagementRequest :one
SELECT developer.resolve_management_request(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(request_kind)::text,sqlc.arg(abandon)::boolean)::jsonb AS result;
