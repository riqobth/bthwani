-- name: ListPublishedBanners :one
SELECT content.list_published_banners(sqlc.arg(placement)::text)::jsonb AS banners;

-- name: OperatorListBanners :one
SELECT content.operator_list_banners()::jsonb AS banners;

-- name: OperatorCreateBanner :one
SELECT content.operator_create_banner(
    sqlc.arg(subject)::uuid,
    sqlc.arg(request_id)::uuid,
    sqlc.arg(placement)::text,
    sqlc.arg(title)::text,
    sqlc.arg(subtitle)::text,
    sqlc.arg(cta_label)::text,
    sqlc.arg(destination)::jsonb,
    sqlc.arg(tone)::text,
    sqlc.arg(status)::text,
    sqlc.arg(sort_order)::integer
)::jsonb AS banner;

-- name: OperatorUpdateBanner :one
SELECT content.operator_update_banner(
    sqlc.arg(target_id)::bigint,
    sqlc.arg(expected_revision)::bigint,
    sqlc.arg(placement)::text,
    sqlc.arg(title)::text,
    sqlc.arg(subtitle)::text,
    sqlc.arg(cta_label)::text,
    sqlc.arg(destination)::jsonb,
    sqlc.arg(tone)::text,
    sqlc.arg(status)::text,
    sqlc.arg(sort_order)::integer
)::jsonb AS banner;

-- name: MoveOperatorBanner :one
SELECT content.move_operator_banner(sqlc.arg(target)::bigint,sqlc.arg(expected)::bigint,
 sqlc.arg(neighbor)::bigint,sqlc.arg(neighbor_expected)::bigint,sqlc.arg(direction)::text)::jsonb AS banners;

-- name: ScheduleOperatorBanner :one
SELECT content.schedule_operator_banner(sqlc.arg(target)::bigint,sqlc.arg(expected)::bigint,
 sqlc.narg(starts)::timestamptz,sqlc.narg(ends)::timestamptz)::jsonb AS banner;

-- name: OperatorBannerImage :one
SELECT content.operator_banner_image(sqlc.arg(target)::bigint)::jsonb AS image;

-- name: SetOperatorBannerImage :one
SELECT content.set_operator_banner_image(sqlc.arg(target)::bigint,sqlc.arg(expected)::bigint,
 sqlc.arg(image)::bytea,sqlc.arg(alt)::text,sqlc.arg(rights)::text,sqlc.arg(actor)::uuid)::jsonb AS banner;

-- name: PublicBannerImage :one
SELECT content.public_banner_image(sqlc.arg(target)::bigint,sqlc.arg(version)::text,sqlc.arg(placement)::text)::bytea AS image;

-- name: PublicBannerPage :one
SELECT content.public_banner_page(sqlc.arg(before_id)::bigint,sqlc.arg(placement)::text)::jsonb AS banners;

-- name: ListCategoryIcons :one
SELECT content.list_category_icons(sqlc.arg(subject)::uuid)::jsonb AS icons;

-- name: SaveCategoryIcon :one
SELECT content.save_category_icon(sqlc.arg(subject)::uuid,sqlc.arg(image)::bytea,
 sqlc.arg(label)::text,sqlc.arg(rights)::text)::jsonb AS icon;

-- name: OperatorCategoryIcon :one
SELECT content.operator_category_icon(sqlc.arg(subject)::uuid,sqlc.arg(version)::text)::bytea AS image;

-- name: PublicCategoryIcon :one
SELECT content.public_category_icon(sqlc.arg(version)::text)::bytea AS image;

-- name: StorePages :one
SELECT content.store_pages(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(public_only)::boolean)::jsonb AS pages;

-- name: StorePageHistory :one
SELECT content.store_page_history(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(kind)::text,sqlc.arg(before_revision)::bigint)::jsonb AS pages;

-- name: ChangeStorePage :one
SELECT content.change_store_page(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(kind)::text,
 sqlc.arg(expected)::bigint,sqlc.arg(request_id)::uuid,sqlc.arg(status)::text,
 sqlc.arg(arabic)::text,sqlc.arg(english)::text)::jsonb AS page;
