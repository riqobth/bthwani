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

-- name: StoreCampaigns :one
SELECT promotions.store_campaigns(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint)::jsonb AS result;

-- name: CreateCampaign :one
SELECT promotions.create_campaign_with_budget(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,
    sqlc.arg(coupon_id)::bigint,sqlc.arg(title)::text,sqlc.arg(starts_at)::timestamptz,
    sqlc.arg(ends_at)::timestamptz,sqlc.arg(opt_in)::boolean,
    sqlc.narg(budget_cap_minor)::bigint,sqlc.narg(budget_currency)::text)::jsonb AS result;

-- name: UpdateStoreCampaign :one
SELECT promotions.update_store_campaign(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,
    sqlc.arg(campaign_id)::bigint,sqlc.arg(revision)::bigint,sqlc.arg(enabled)::boolean,
    sqlc.arg(opt_in)::boolean)::jsonb AS result;

-- name: OperatorCampaigns :one
SELECT promotions.operator_campaigns()::jsonb AS result;

-- name: FeatureCampaign :one
SELECT promotions.feature_campaign(sqlc.arg(subject)::uuid,sqlc.arg(campaign_id)::bigint,
    sqlc.arg(revision)::bigint,sqlc.arg(featured)::boolean)::jsonb AS result;

-- name: FeaturedCampaigns :one
SELECT promotions.featured_campaigns()::jsonb AS result;

-- name: StoreCampaignResults :one
SELECT promotions.campaign_results(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,sqlc.arg(days)::integer)::jsonb AS result;

-- name: OperatorCampaignResults :one
SELECT promotions.operator_campaign_results(sqlc.arg(subject)::uuid,sqlc.arg(days)::integer)::jsonb AS result;

-- name: PublicStoreCampaigns :one
SELECT promotions.public_store_campaigns(sqlc.arg(store_id)::bigint)::jsonb AS result;

-- name: PublicCampaignPage :one
SELECT promotions.public_campaign_page(sqlc.arg(before_id)::bigint)::jsonb AS result;

-- name: PublicCampaignDetail :one
SELECT promotions.public_campaign_detail(sqlc.arg(store_id)::bigint,sqlc.arg(campaign_id)::bigint,
 sqlc.arg(market)::boolean)::jsonb AS result;

-- name: PreviewStoreCoupon :one
SELECT promotions.preview_store_coupon(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(code)::text,sqlc.arg(title)::text,sqlc.arg(kind)::text,sqlc.arg(value)::bigint,
 sqlc.narg(currency)::text,sqlc.arg(minimum)::bigint,sqlc.narg(maximum)::integer,sqlc.arg(active)::boolean,
 sqlc.narg(starts)::timestamptz,sqlc.narg(expires)::timestamptz,sqlc.arg(subtotal)::bigint,sqlc.arg(order_currency)::text)::jsonb AS result;

-- name: ReadLoyaltyAccount :one
SELECT promotions.read_loyalty_account(
    sqlc.arg(subject)::uuid,
    sqlc.arg(program_scope)::text,
    sqlc.narg(store_id)::bigint,
    sqlc.narg(person_id)::bigint
)::jsonb AS account;

-- name: EarnLoyaltyPoints :one
SELECT promotions.earn_loyalty_points(
    sqlc.arg(request_id)::uuid,
    sqlc.arg(program_scope)::text,
    sqlc.narg(store_id)::bigint,
    sqlc.arg(person_id)::bigint,
    sqlc.arg(points)::bigint,
    sqlc.arg(funding_party)::text,
    sqlc.narg(order_id)::bigint
)::jsonb AS result;

-- name: RedeemLoyaltyPoints :one
SELECT promotions.redeem_loyalty_points(
    sqlc.arg(subject)::uuid,
    sqlc.arg(request_id)::uuid,
    sqlc.arg(program_scope)::text,
    sqlc.narg(store_id)::bigint,
    sqlc.arg(person_id)::bigint,
    sqlc.arg(points)::bigint,
    sqlc.arg(funding_party)::text,
    sqlc.narg(order_id)::bigint
)::jsonb AS result;

-- name: ReverseLoyaltyPoints :one
SELECT promotions.reverse_loyalty_points(
    sqlc.arg(request_id)::uuid,
    sqlc.arg(program_scope)::text,
    sqlc.narg(store_id)::bigint,
    sqlc.arg(person_id)::bigint,
    sqlc.arg(points_delta)::bigint,
    sqlc.arg(funding_party)::text,
    sqlc.narg(order_id)::bigint
)::jsonb AS result;

-- name: ReserveCampaignBudget :one
SELECT promotions.reserve_campaign_budget(
    sqlc.arg(request_id)::uuid,
    sqlc.arg(campaign_key)::text,
    sqlc.arg(order_id)::bigint,
    sqlc.arg(amount_minor)::bigint,
    sqlc.arg(funding_party)::text
)::jsonb AS result;

-- name: ReleaseCampaignBudget :one
SELECT promotions.release_campaign_budget(
    sqlc.arg(request_id)::uuid,
    sqlc.arg(campaign_key)::text,
    sqlc.arg(order_id)::bigint,
    sqlc.arg(amount_minor)::bigint,
    sqlc.arg(funding_party)::text
)::jsonb AS result;

-- name: ReadOperatorLoyaltyAccount :one
SELECT promotions.read_operator_loyalty_account(
    sqlc.arg(subject)::uuid,
    sqlc.arg(program_scope)::text,
    sqlc.narg(store_id)::bigint,
    sqlc.arg(person_id)::bigint
)::jsonb AS account;

-- name: ReadLoyaltyProgram :one
SELECT promotions.read_loyalty_program(sqlc.arg(subject)::uuid, sqlc.arg(program_scope)::text, sqlc.narg(store_id)::bigint)::jsonb AS program;

-- name: WriteLoyaltyProgram :one
SELECT promotions.write_loyalty_program(
    sqlc.arg(subject)::uuid, sqlc.arg(request_id)::uuid, sqlc.arg(program_scope)::text, sqlc.narg(store_id)::bigint,
    sqlc.arg(expected_revision)::bigint, sqlc.arg(active)::boolean, sqlc.arg(currency)::text,
    sqlc.arg(points_per_unit)::bigint, sqlc.arg(eligible_minor_per_unit)::bigint,
    sqlc.arg(eligible_store_ids)::bigint[], sqlc.arg(funding_party)::text
)::jsonb AS program;
