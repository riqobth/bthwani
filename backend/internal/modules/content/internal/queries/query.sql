-- name: ListPublishedBanners :one
SELECT content.list_published_banners()::jsonb AS banners;

-- name: OperatorListBanners :one
SELECT content.operator_list_banners()::jsonb AS banners;

-- name: OperatorCreateBanner :one
SELECT content.operator_create_banner(
    sqlc.arg(title)::text,
    sqlc.arg(subtitle)::text,
    sqlc.arg(cta_label)::text,
    sqlc.arg(target_route)::text,
    sqlc.arg(tone)::text,
    sqlc.arg(status)::text,
    sqlc.arg(sort_order)::integer
)::jsonb AS banner;

-- name: OperatorUpdateBanner :one
SELECT content.operator_update_banner(
    sqlc.arg(target_id)::bigint,
    sqlc.arg(expected_revision)::bigint,
    sqlc.arg(title)::text,
    sqlc.arg(subtitle)::text,
    sqlc.arg(cta_label)::text,
    sqlc.arg(target_route)::text,
    sqlc.arg(tone)::text,
    sqlc.arg(status)::text,
    sqlc.arg(sort_order)::integer
)::jsonb AS banner;
