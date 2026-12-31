-- name: PublicCategories :one
SELECT classifieds.public_categories();

-- name: PublicListingPage :one
SELECT classifieds.public_listing_page(
    sqlc.narg('category_id')::bigint,
    sqlc.narg('city_id')::bigint,
    sqlc.narg('query_text')::text,
    sqlc.narg('min_price')::bigint,
    sqlc.narg('max_price')::bigint,
    sqlc.narg('currency')::text,
    sqlc.arg('after_offset')::integer
);

-- name: PublicListingDetail :one
SELECT classifieds.public_listing_detail(sqlc.arg('target_id')::bigint);

-- name: RevealListingContact :one
SELECT classifieds.reveal_listing_contact(
    sqlc.arg('subject')::uuid,
    sqlc.arg('target_id')::bigint,
    sqlc.arg('method')::text
);

-- name: MyListingPage :one
SELECT classifieds.my_listing_page(
    sqlc.arg('subject')::uuid,
    sqlc.arg('after_offset')::integer
);

-- name: SaveListing :one
SELECT classifieds.save_listing(
    sqlc.arg('subject')::uuid,
    sqlc.arg('command_id')::uuid,
    sqlc.narg('target_id')::bigint,
    sqlc.narg('expected_revision')::bigint,
    sqlc.arg('body')::jsonb
);

-- name: TransitionListing :one
SELECT classifieds.transition_listing(
    sqlc.arg('subject')::uuid,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('target_id')::bigint,
    sqlc.arg('expected_revision')::bigint,
    sqlc.arg('action')::text
);

-- name: CreateReport :one
SELECT classifieds.create_report(
    sqlc.arg('subject')::uuid,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('target_id')::bigint,
    sqlc.arg('body')::jsonb
);

-- name: OperatorListingPage :one
SELECT classifieds.operator_listing_page(
    sqlc.narg('filter_state')::text,
    sqlc.arg('after_offset')::integer
);

-- name: OperatorDecideListing :one
SELECT classifieds.operator_decide_listing(
    sqlc.arg('actor')::uuid,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('target_id')::bigint,
    sqlc.arg('expected_revision')::bigint,
    sqlc.arg('body')::jsonb
);

-- name: OperatorReportPage :one
SELECT classifieds.operator_report_page(
    sqlc.narg('filter_state')::text,
    sqlc.arg('after_offset')::integer
);

-- name: OperatorResolveReport :one
SELECT classifieds.operator_resolve_report(
    sqlc.arg('actor')::uuid,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('report_id')::bigint,
    sqlc.arg('body')::jsonb
);
