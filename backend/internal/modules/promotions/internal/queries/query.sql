-- name: ListStoreCoupons :one
SELECT promotions.list_store_coupons(sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint)::jsonb AS coupons;

-- name: CreateStoreCoupon :one
SELECT promotions.create_store_coupon(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_store)::bigint,
    sqlc.arg(coupon_code)::text,
    sqlc.arg(coupon_title)::text,
    sqlc.arg(discount_type)::text,
    sqlc.arg(discount_value)::bigint,
    sqlc.narg(currency)::text,
    sqlc.arg(min_subtotal_minor)::bigint,
    sqlc.narg(max_redemptions)::integer,
    sqlc.arg(active)::boolean,
    sqlc.narg(starts_at)::timestamptz,
    sqlc.narg(expires_at)::timestamptz
)::jsonb AS coupon;

-- name: SetStoreCouponActive :one
SELECT promotions.set_store_coupon_active(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_store)::bigint,
    sqlc.arg(coupon_id)::bigint,
    sqlc.arg(expected_revision)::bigint,
    sqlc.arg(next_active)::boolean
)::jsonb AS coupon;

-- name: ValidateStoreCoupon :one
SELECT promotions.validate_store_coupon(
    sqlc.arg(target_store)::bigint,
    sqlc.arg(coupon_code)::text,
    sqlc.arg(subtotal_minor)::bigint,
    sqlc.arg(order_currency)::text
)::jsonb AS result;

-- name: OperatorListCoupons :one
SELECT promotions.operator_list_coupons()::jsonb AS coupons;

-- name: SetStoreCouponSchedule :one
SELECT promotions.set_store_coupon_schedule(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(coupon_id)::bigint,sqlc.arg(expected_revision)::bigint,sqlc.narg(starts_at)::timestamptz,
 sqlc.narg(expires_at)::timestamptz)::jsonb AS coupon;
