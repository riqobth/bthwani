-- name: ListStoreCoupons :one
SELECT promotions.list_store_coupons(sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint)::jsonb AS coupons;

-- name: CreateStoreCoupon :one
SELECT promotions.create_store_coupon_with_eligibility(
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
    sqlc.narg(expires_at)::timestamptz,
    sqlc.arg(first_order)::boolean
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

-- name: ReadLoyaltyReviewPage :one
SELECT promotions.read_loyalty_review_page(sqlc.arg(subject)::uuid,sqlc.narg(before_order)::bigint)::jsonb AS result;

-- name: ReadMyLoyaltyAccounts :one
SELECT promotions.read_my_loyalty_accounts(sqlc.arg(subject)::uuid,sqlc.narg(before_account)::bigint)::jsonb AS result;

-- name: PublicDiscountQuote :one
SELECT promotions.public_discount_quote(sqlc.arg(store_id)::bigint,sqlc.arg(subtotal)::bigint,sqlc.arg(currency)::text)::jsonb AS result;

-- name: CustomerDiscountQuote :one
SELECT promotions.customer_discount_quote(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,
 sqlc.arg(subtotal)::bigint,sqlc.arg(currency)::text)::jsonb AS result;

-- name: CustomerCouponValidation :one
SELECT promotions.customer_coupon_validation(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,
 sqlc.arg(code)::text,sqlc.arg(subtotal)::bigint,sqlc.arg(currency)::text)::jsonb AS result;

-- name: IssueCustomerCouponCode :one
SELECT promotions.issue_customer_coupon_code(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,
 sqlc.arg(code_digest)::bytea)::jsonb AS result;

-- name: RevokeCustomerCouponCode :one
SELECT promotions.revoke_customer_coupon_code(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint)::boolean AS result;

-- name: CreateBoundStoreCoupon :one
SELECT promotions.create_bound_store_coupon(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(coupon_code)::text,sqlc.arg(coupon_title)::text,sqlc.arg(discount_type)::text,
 sqlc.arg(discount_value)::bigint,sqlc.narg(currency)::text,sqlc.arg(min_subtotal_minor)::bigint,
 sqlc.narg(max_redemptions)::integer,sqlc.arg(active)::boolean,sqlc.narg(starts_at)::timestamptz,
 sqlc.narg(expires_at)::timestamptz,sqlc.arg(first_order)::boolean,sqlc.arg(request_id)::uuid,
 sqlc.arg(code_digest)::bytea)::jsonb AS coupon;

-- name: CreateQuantityStoreCoupon :one
SELECT promotions.create_quantity_store_coupon(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(coupon_code)::text,sqlc.arg(coupon_title)::text,sqlc.arg(reward_bps)::bigint,
 sqlc.arg(min_sub)::bigint,sqlc.narg(max_red)::integer,sqlc.arg(active)::boolean,
 sqlc.narg(starts_at)::timestamptz,sqlc.narg(expires_at)::timestamptz,sqlc.arg(first_order)::boolean,
 sqlc.arg(buy_qty)::integer,sqlc.arg(reward_qty)::integer,sqlc.arg(qualifying)::bigint[],
 sqlc.arg(rewards)::bigint[],sqlc.narg(request_id)::uuid,sqlc.narg(code_digest)::bytea)::jsonb AS coupon;

-- name: QuantityPublicQuote :one
SELECT promotions.quantity_public_quote(sqlc.narg(subject)::uuid,sqlc.arg(store_id)::bigint,
 sqlc.arg(subtotal)::bigint,sqlc.arg(currency)::text,sqlc.arg(items)::jsonb)::jsonb AS result;

-- name: QuantityPrivateQuote :one
SELECT promotions.quantity_private_quote(sqlc.narg(subject)::uuid,sqlc.arg(store_id)::bigint,
 sqlc.arg(code)::text,sqlc.arg(subtotal)::bigint,sqlc.arg(currency)::text,sqlc.arg(items)::jsonb)::jsonb AS result;

-- name: QuantityCheckoutQuote :one
SELECT promotions.quantity_checkout_quote(sqlc.narg(subject)::uuid,sqlc.arg(store_id)::bigint,
 sqlc.arg(subtotal)::bigint,sqlc.arg(currency)::text,sqlc.arg(items)::jsonb,sqlc.arg(allow_platform)::boolean)::jsonb AS result;

-- name: SyntheticPrizeWheelState :one
SELECT promotions.synthetic_wheel_state(sqlc.arg(subject)::uuid,sqlc.arg(operator_view)::boolean);

-- name: SpinSyntheticPrizeWheel :one
SELECT promotions.spin_synthetic_wheel(sqlc.arg(subject)::uuid,sqlc.arg(roll)::integer);

-- name: SetSyntheticPrizeWheelBudget :one
SELECT promotions.set_synthetic_wheel_budget(sqlc.arg(subject)::uuid,sqlc.arg(request_key)::uuid,
 sqlc.arg(expected)::integer,sqlc.arg(cap)::integer);

-- name: ReadSyntheticDeliveryPlans :one
SELECT promotions.read_synthetic_delivery_plans(sqlc.arg(subject)::uuid,sqlc.arg(operator_view)::boolean);

-- name: ReadSyntheticDeliveryStores :one
SELECT promotions.read_synthetic_delivery_stores(sqlc.arg(subject)::uuid);

-- name: ReadSyntheticDeliverySubscription :one
SELECT promotions.read_synthetic_delivery_subscription(sqlc.arg(subject)::uuid);

-- name: WriteSyntheticDelivery :one
SELECT promotions.write_synthetic_delivery(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(kind)::text,sqlc.arg(payload)::jsonb);
