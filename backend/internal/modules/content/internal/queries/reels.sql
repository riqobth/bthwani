-- name: ListPublishedReels :one
SELECT content.list_published_reels(sqlc.arg(target_types)::text[],sqlc.arg(limit_count)::integer)::jsonb AS result;

-- name: GetPublishedReelMedia :one
SELECT content.get_published_reel_media(
    sqlc.arg(reel_id)::bigint,
    sqlc.arg(kind)::text,
    sqlc.arg(sha256)::text
)::bytea AS data;

-- name: OperatorListReels :one
SELECT content.operator_list_reels(
    sqlc.arg(subject)::uuid,
    sqlc.narg(status)::text,
    sqlc.arg(limit_count)::integer,
    sqlc.narg(before_id)::bigint
)::jsonb AS result;

-- name: OperatorGetReelMedia :one
SELECT content.operator_get_reel_media(
    sqlc.arg(subject)::uuid,
    sqlc.arg(reel_id)::bigint,
    sqlc.arg(kind)::text,
    sqlc.arg(sha256)::text
)::bytea AS data;

-- name: OperatorCreateReel :one
SELECT content.operator_create_reel(
    sqlc.arg(subject)::uuid,
    sqlc.arg(request_id)::uuid,
    sqlc.arg(store_id)::bigint,
    sqlc.arg(target_type)::text,
    sqlc.arg(target_id)::bigint,
    sqlc.arg(title)::text,
    sqlc.narg(description)::text,
    sqlc.arg(video_data)::bytea,
    sqlc.arg(video_sha256)::text,
    sqlc.narg(cover_image)::bytea,
    sqlc.narg(cover_sha256)::text,
    sqlc.arg(rights_reference)::text,
    sqlc.arg(rights_confirmed)::boolean,
    sqlc.arg(sort_order)::integer,
    sqlc.narg(starts_at)::timestamptz,
    sqlc.narg(ends_at)::timestamptz,
    sqlc.arg(publish)::boolean
)::jsonb AS result;

-- name: OperatorReviewReel :one
SELECT content.operator_review_reel(
    sqlc.arg(subject)::uuid,
    sqlc.arg(reel_id)::bigint,
    sqlc.arg(expected_revision)::integer,
    sqlc.arg(action)::text,
    sqlc.narg(note)::text,
    sqlc.narg(sort_order)::integer,
    sqlc.narg(starts_at)::timestamptz,
    sqlc.narg(ends_at)::timestamptz
)::jsonb AS result;

-- name: MerchantListStoreReels :one
SELECT content.merchant_list_store_reels(
    sqlc.arg(subject)::uuid,
    sqlc.arg(store_id)::bigint
)::jsonb AS result;

-- name: MerchantSubmitStoreReel :one
SELECT content.merchant_submit_store_reel(
    sqlc.arg(subject)::uuid,
    sqlc.arg(store_id)::bigint,
    sqlc.arg(request_id)::uuid,
    sqlc.arg(target_type)::text,
    sqlc.arg(target_id)::bigint,
    sqlc.arg(title)::text,
    sqlc.narg(description)::text,
    sqlc.arg(video_data)::bytea,
    sqlc.arg(video_sha256)::text,
    sqlc.narg(cover_image)::bytea,
    sqlc.narg(cover_sha256)::text,
    sqlc.arg(rights_reference)::text,
    sqlc.arg(rights_confirmed)::boolean
)::jsonb AS result;

-- name: OperatorServiceReels :one
SELECT content.operator_list_service_reels(sqlc.arg(subject)::uuid,sqlc.arg(service)::text,
 sqlc.narg(status)::text,sqlc.arg(limit_count)::integer,sqlc.narg(before_id)::bigint)::jsonb AS result;
