-- name: ListGroupCandidates :one
SELECT fulfillment.list_group_candidates(
    sqlc.arg(subject)::uuid,
    sqlc.narg(before_id)::bigint
)::jsonb AS result;

-- name: ListGroupReadyRequests :one
SELECT fulfillment.list_group_ready_requests(
    sqlc.arg(subject)::uuid,
    sqlc.narg(before_id)::bigint
)::jsonb AS result;

-- name: ListGroups :one
SELECT fulfillment.list_groups(
    sqlc.arg(subject)::uuid,
    sqlc.arg(audience)::text,
    sqlc.narg(before_id)::bigint
)::jsonb AS result;

-- name: CreateGroup :one
SELECT fulfillment.create_group(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_key)::uuid,
    sqlc.arg(captain)::bigint,
    sqlc.arg(vehicle)::bigint,
    sqlc.arg(selection_rev)::bigint,
    sqlc.arg(identity_rev)::bigint,
    sqlc.arg(requests)::jsonb
)::jsonb AS result;

-- name: RespondGroup :one
SELECT fulfillment.respond_group(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_key)::uuid,
    sqlc.arg(target)::bigint,
    sqlc.arg(expected)::bigint,
    sqlc.arg(action)::text
)::jsonb AS result;

-- name: CancelGroupItem :one
SELECT fulfillment.cancel_group_item(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_key)::uuid,
    sqlc.arg(target)::bigint,
    sqlc.arg(request)::bigint,
    sqlc.arg(expected_group)::bigint,
    sqlc.arg(expected_item)::bigint
)::jsonb AS result;

-- name: ActGroupItem :one
SELECT fulfillment.act_group_item(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_key)::uuid,
    sqlc.arg(target)::bigint,
    sqlc.arg(request)::bigint,
    sqlc.arg(expected_group)::bigint,
    sqlc.arg(expected_item)::bigint,
    sqlc.arg(action)::text,
    sqlc.narg(note)::text
)::jsonb AS result;

-- name: CaptainGroupItemDetails :one
SELECT fulfillment.captain_group_item_details(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target)::bigint,
    sqlc.arg(request)::bigint
)::jsonb AS result;

-- name: ConfirmGroupDelivery :one
SELECT fulfillment.confirm_group_delivery(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_key)::uuid,
    sqlc.arg(target)::bigint,
    sqlc.arg(request)::bigint,
    sqlc.arg(expected_item)::bigint,
    sqlc.arg(proof)::text
)::jsonb AS result;

-- name: CustomerGroupDeliveries :one
SELECT fulfillment.customer_group_deliveries(
    sqlc.arg(subject)::uuid,
    sqlc.narg(before_id)::bigint
)::jsonb AS result;

-- name: ListGroupHubItems :one
SELECT fulfillment.list_group_hub_items(
    sqlc.arg(subject)::uuid,
    sqlc.narg(before_id)::bigint
)::jsonb AS result;

-- name: ListLegacyGroups :one
SELECT fulfillment.list_legacy_groups(
    sqlc.arg(subject)::uuid
)::jsonb AS result;

-- name: ResolveLegacyGroup :one
SELECT fulfillment.resolve_legacy_group(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_key)::uuid,
    sqlc.arg(target)::bigint,
    sqlc.arg(expected)::bigint,
    sqlc.arg(note)::text
)::jsonb AS result;

-- name: ConfirmLegacyDelivery :one
SELECT fulfillment.confirm_legacy_delivery(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_key)::uuid,
    sqlc.arg(target)::bigint,
    sqlc.arg(expected)::bigint
)::jsonb AS result;
