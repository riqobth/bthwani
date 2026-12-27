-- name: OperatorPurchase :one
SELECT to_jsonb(q)::jsonb AS row_json
FROM shopping.operator_purchase(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_request_id)::bigint
) AS q;

-- name: BeginPurchase :one
SELECT shopping.begin_purchase(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_request_id)::bigint,
    sqlc.arg(expected_revision)::bigint,
    sqlc.arg(target_command_id)::uuid
)::bigint AS next_revision;

-- name: RecordPurchaseOutcome :one
SELECT shopping.record_purchase_outcome(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_request_id)::bigint,
    sqlc.arg(expected_revision)::bigint,
    sqlc.arg(target_command_id)::uuid,
    sqlc.arg(outcome)::text,
    sqlc.narg(ext_ref)::text,
    sqlc.narg(diag)::text
)::bigint AS next_revision;

-- name: ListCustomerRequests :many
SELECT
    p.id,
    p.product_url,
    p.options_text,
    p.quantity,
    p.state,
    p.accepted_quote_revision,
    p.revision,
    p.created_at,
    p.updated_at,
    p.quote::jsonb AS quote,
    p.destination::jsonb AS destination,
    coalesce(shopping.request_site_name(sqlc.arg(subject)::uuid, p.id), '')::text AS site_name
FROM shopping.list_customer_requests_with_destination(
    sqlc.arg(subject)::uuid,
    sqlc.narg(before_id)::bigint
) p;

-- name: ListOperatorRequests :many
SELECT
    p.id,
    p.product_url,
    p.options_text,
    p.quantity,
    p.state,
    p.accepted_quote_revision,
    p.revision,
    p.created_at,
    p.updated_at,
    p.quote::jsonb AS quote,
    p.destination::jsonb AS destination,
    coalesce(shopping.request_site_name(sqlc.arg(subject)::uuid, p.id), '')::text AS site_name
FROM shopping.list_operator_requests(
    sqlc.arg(subject)::uuid,
    sqlc.narg(before_id)::bigint
) p;

-- name: CustomerRequestByKey :one
SELECT
    p.id,
    p.product_url,
    p.options_text,
    p.quantity,
    p.state,
    p.accepted_quote_revision,
    p.revision,
    p.created_at,
    p.updated_at,
    p.quote::jsonb AS quote,
    p.destination::jsonb AS destination,
    coalesce(shopping.request_site_name(sqlc.arg(subject)::uuid, p.id), '')::text AS site_name
FROM shopping.customer_request_with_destination_by_key(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_key)::uuid
) p;

-- name: AttachDestination :one
SELECT shopping.attach_destination(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target)::bigint,
    sqlc.arg(expected_revision)::bigint,
    sqlc.arg(selection)::jsonb
)::bigint AS next_revision;

-- name: CancelRequest :one
SELECT shopping.cancel_request(
    sqlc.arg(subject)::uuid,
    sqlc.arg(request_id)::bigint,
    sqlc.arg(expected_revision)::bigint
)::bigint AS next_revision;

-- name: IssueQuote :one
SELECT shopping.issue_quote_with_estimate(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_request_id)::bigint,
    sqlc.arg(expected_revision)::bigint,
    sqlc.arg(quote_revision)::bigint,
    sqlc.arg(curr)::text,
    sqlc.arg(product_minor)::bigint,
    sqlc.arg(international_ship_minor)::bigint,
    sqlc.arg(duties_fees_minor)::bigint,
    sqlc.arg(local_delivery_minor)::bigint,
    sqlc.arg(expires_at)::timestamptz,
    sqlc.arg(estimated_delivery_at)::timestamptz
)::bigint AS next_revision;

-- name: AcceptQuote :one
SELECT shopping.accept_quote(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_request_id)::bigint,
    sqlc.arg(expected_revision)::bigint,
    sqlc.arg(target_quote_revision)::bigint
)::bigint AS next_revision;

-- name: RecordHubReceipt :one
SELECT shopping.record_hub_receipt(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_request_id)::bigint,
    sqlc.arg(expected_revision)::bigint,
    sqlc.arg(note)::text
)::bigint AS next_revision;

-- name: ListHubRequests :many
SELECT
    id,
    product_url,
    options_text,
    quantity,
    state,
    revision,
    purchase_ref,
    condition_note,
    received_at,
    from_revision,
    purchase_verified
FROM shopping.list_hub_requests(
    sqlc.arg(subject)::uuid,
    sqlc.narg(before_id)::bigint
);

-- name: CreateRequestForSite :one
SELECT to_jsonb(q)::jsonb AS row_json
FROM shopping.create_request_for_site(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_key)::uuid,
    sqlc.arg(product_url)::text,
    sqlc.arg(options_text)::text,
    sqlc.arg(quantity)::bigint,
    sqlc.arg(destination)::jsonb,
    sqlc.arg(site)::bigint
) AS q;

-- name: ListSites :one
SELECT shopping.list_sites(
    sqlc.narg(subject)::uuid,
    sqlc.arg(include_inactive)::boolean
)::jsonb AS sites;

-- name: SaveSite :one
SELECT shopping.save_site(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target)::bigint,
    sqlc.narg(target_key)::uuid,
    sqlc.narg(expected_revision)::bigint,
    sqlc.arg(name)::text,
    sqlc.arg(domain)::text,
    sqlc.arg(enabled)::boolean
)::jsonb AS site;

-- name: ListGroupCandidates :one
SELECT shopping.list_group_candidates(
    sqlc.arg(subject)::uuid,
    sqlc.narg(before_id)::bigint
)::jsonb AS result;

-- name: ListGroupReadyRequests :one
SELECT shopping.list_group_ready_requests(
    sqlc.arg(subject)::uuid,
    sqlc.narg(before_id)::bigint
)::jsonb AS result;

-- name: ListGroups :one
SELECT shopping.list_groups(
    sqlc.arg(subject)::uuid,
    sqlc.arg(audience)::text,
    sqlc.narg(before_id)::bigint
)::jsonb AS result;

-- name: CreateGroup :one
SELECT shopping.create_group(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_key)::uuid,
    sqlc.arg(captain)::bigint,
    sqlc.arg(vehicle)::bigint,
    sqlc.arg(selection_rev)::bigint,
    sqlc.arg(identity_rev)::bigint,
    sqlc.arg(requests)::jsonb
)::jsonb AS result;

-- name: RespondGroup :one
SELECT shopping.respond_group(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_key)::uuid,
    sqlc.arg(target)::bigint,
    sqlc.arg(expected)::bigint,
    sqlc.arg(action)::text
)::jsonb AS result;

-- name: CancelGroupItem :one
SELECT shopping.cancel_group_item(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_key)::uuid,
    sqlc.arg(target)::bigint,
    sqlc.arg(request)::bigint,
    sqlc.arg(expected_group)::bigint,
    sqlc.arg(expected_item)::bigint
)::jsonb AS result;

-- name: ActGroupItem :one
SELECT shopping.act_group_item(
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
SELECT shopping.captain_group_item_details(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target)::bigint,
    sqlc.arg(request)::bigint
)::jsonb AS result;

-- name: ConfirmGroupDelivery :one
SELECT shopping.confirm_group_delivery(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_key)::uuid,
    sqlc.arg(target)::bigint,
    sqlc.arg(request)::bigint,
    sqlc.arg(expected_item)::bigint,
    sqlc.arg(proof)::text
)::jsonb AS result;

-- name: CustomerGroupDeliveries :one
SELECT shopping.customer_group_deliveries(
    sqlc.arg(subject)::uuid,
    sqlc.narg(before_id)::bigint
)::jsonb AS result;

-- name: ListGroupHubItems :one
SELECT shopping.list_group_hub_items(
    sqlc.arg(subject)::uuid,
    sqlc.narg(before_id)::bigint
)::jsonb AS result;

-- name: ListLegacyGroups :one
SELECT shopping.list_legacy_groups(
    sqlc.arg(subject)::uuid
)::jsonb AS result;

-- name: ResolveLegacyGroup :one
SELECT shopping.resolve_legacy_group(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_key)::uuid,
    sqlc.arg(target)::bigint,
    sqlc.arg(expected)::bigint,
    sqlc.arg(note)::text
)::jsonb AS result;

-- name: ConfirmLegacyDelivery :one
SELECT shopping.confirm_legacy_delivery(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_key)::uuid,
    sqlc.arg(target)::bigint,
    sqlc.arg(expected)::bigint
)::jsonb AS result;
