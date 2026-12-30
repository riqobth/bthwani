-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION promotions.campaign_available(c promotions.campaigns, at_time timestamptz) RETURNS boolean
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT c.enabled AND c.starts_at<=at_time AND c.ends_at>at_time
  AND (c.budget_cap_minor IS NULL OR c.spent_minor<c.budget_cap_minor)
  AND EXISTS(SELECT FROM merchants.published_stores m WHERE m.id=c.store_id)
  AND EXISTS(SELECT FROM promotions.coupons k WHERE k.id=c.coupon_id AND k.store_id=c.store_id
   AND k.active AND (k.starts_at IS NULL OR k.starts_at<=at_time)
   AND (k.expires_at IS NULL OR k.expires_at>at_time)
   AND (k.max_redemptions IS NULL OR k.redeemed_count<k.max_redemptions));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.campaign_available(c promotions.campaigns, at_time timestamptz) FROM PUBLIC;

CREATE OR REPLACE VIEW promotions.public_campaigns AS
 SELECT c.id,
    c.store_id,
    s.name AS store_name,
    c.title,
    k.code,
    k.discount_type,
    k.discount_value,
    k.currency,
    k.min_subtotal_minor,
    GREATEST(c.starts_at, k.starts_at) AS starts_at,
    LEAST(c.ends_at, k.expires_at) AS ends_at,
    (c.platform_opt_in AND c.featured AND (EXISTS ( SELECT
           FROM merchants.discoverable_stores m
          WHERE (m.id = c.store_id)))) AS marketplace
   FROM ((promotions.campaigns c
     JOIN merchants.published_stores s ON ((s.id = c.store_id)))
     JOIN promotions.coupons k ON (((k.id = c.coupon_id) AND (k.store_id = c.store_id))))
  WHERE promotions.campaign_available(c,statement_timestamp());

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.redeem_order_coupon(target_store bigint, coupon_code text, target_order bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    norm_code text;
    c promotions.coupons;
    camp promotions.campaigns;
    ord commerce.orders;
    now_ts timestamptz;
    discount bigint := 0;
    next_spent bigint;
    exhausted boolean;
    linked_campaign_id bigint;
BEGIN
    norm_code := upper(btrim(coalesce(coupon_code, '')));
    IF char_length(norm_code) NOT BETWEEN 3 AND 32 OR norm_code !~ '^[A-Z0-9_-]+$' THEN
        RAISE EXCEPTION 'invalid coupon code' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO ord FROM commerce.orders WHERE id = target_order AND store_id = target_store FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'order not found for coupon redemption' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO c FROM promotions.coupons
    WHERE store_id = target_store AND code = norm_code
    FOR UPDATE;
    IF NOT FOUND OR NOT c.active THEN
        RAISE EXCEPTION 'coupon unavailable' USING ERRCODE = '40001';
    END IF;
    -- Coupon and campaign locks precede the time and publication check.
    SELECT * INTO camp FROM promotions.campaigns
    WHERE store_id = target_store AND coupon_id = c.id
    ORDER BY id DESC LIMIT 1 FOR UPDATE;
    now_ts := clock_timestamp();
    IF camp.id IS NOT NULL AND NOT promotions.campaign_available(camp, now_ts) THEN
        RAISE EXCEPTION 'campaign unavailable' USING ERRCODE = '40001';
    END IF;
    IF c.starts_at IS NOT NULL AND now_ts < c.starts_at THEN
        RAISE EXCEPTION 'coupon not started' USING ERRCODE = '40001';
    END IF;
    IF c.expires_at IS NOT NULL AND now_ts >= c.expires_at THEN
        RAISE EXCEPTION 'coupon expired' USING ERRCODE = '40001';
    END IF;
    IF c.max_redemptions IS NOT NULL AND c.redeemed_count >= c.max_redemptions THEN
        RAISE EXCEPTION 'coupon limit reached' USING ERRCODE = '40001';
    END IF;
    IF c.discount_type = 'fixed_minor' AND c.currency <> ord.currency THEN
        RAISE EXCEPTION 'coupon currency mismatch' USING ERRCODE = '40001';
    END IF;
    IF ord.total_minor < c.min_subtotal_minor THEN
        RAISE EXCEPTION 'coupon min subtotal not met' USING ERRCODE = '40001';
    END IF;
    IF c.discount_type = 'fixed_minor' THEN
        discount := least(c.discount_value, ord.total_minor);
    ELSE
        discount := least(promotions.percent_discount_minor(ord.total_minor, c.discount_value), ord.total_minor);
    END IF;
    IF camp.id IS NOT NULL THEN
        linked_campaign_id := camp.id;
        IF camp.budget_cap_minor IS NOT NULL THEN
            IF camp.budget_currency <> ord.currency THEN
                RAISE EXCEPTION 'campaign budget currency mismatch' USING ERRCODE = '40001';
            END IF;
            IF camp.spent_minor >= camp.budget_cap_minor OR camp.spent_minor + discount > camp.budget_cap_minor THEN
                RAISE EXCEPTION 'campaign budget exhausted' USING ERRCODE = '40001';
            END IF;
            next_spent := camp.spent_minor + discount;
            exhausted := next_spent >= camp.budget_cap_minor;
            UPDATE promotions.campaigns
            SET spent_minor = next_spent,
                enabled = CASE WHEN exhausted THEN false ELSE enabled END,
                budget_exhausted_at = CASE WHEN exhausted THEN now_ts ELSE budget_exhausted_at END,
                revision = revision + 1
            WHERE id = camp.id;
        END IF;
    END IF;
    UPDATE promotions.coupons
    SET redeemed_count = redeemed_count + 1,
        revision = revision + 1,
        updated_at = now_ts
    WHERE id = c.id;
    INSERT INTO promotions.order_redemptions (
        order_id, coupon_id, campaign_id, store_id, code, title, funding_source,
        discount_type, discount_value, currency,
        subtotal_minor, discount_minor, final_total_minor, redeemed_at
    ) VALUES (
        ord.id, c.id, linked_campaign_id, ord.store_id, c.code, c.title, c.funding_source,
        c.discount_type, c.discount_value, ord.currency,
        ord.total_minor, discount, ord.total_minor - discount, now_ts
    );
    RETURN discount;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.redeem_order_coupon(target_store bigint, coupon_code text, target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.validate_store_coupon(target_store bigint, coupon_code text, subtotal_minor bigint, order_currency text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    c promotions.coupons;
    camp promotions.campaigns;
    ev jsonb;
    norm_curr text;
    disc bigint;
BEGIN
    norm_curr := upper(btrim(coalesce(order_currency, '')));
    IF subtotal_minor IS NULL OR subtotal_minor < 0 OR norm_curr !~ '^[A-Z]{3}$' THEN
        RETURN jsonb_build_object('valid', false, 'reason', 'invalid_subtotal', 'discountMinor', 0, 'finalSubtotalMinor', coalesce(subtotal_minor, 0));
    END IF;
    IF NOT EXISTS (SELECT FROM merchants.published_stores WHERE id = target_store) THEN
        RETURN jsonb_build_object('valid', false, 'reason', 'store_unavailable', 'discountMinor', 0, 'finalSubtotalMinor', subtotal_minor);
    END IF;
    SELECT * INTO c FROM promotions.coupons WHERE store_id = target_store AND code = upper(btrim(coalesce(coupon_code, '')));
    IF NOT FOUND THEN
        RETURN jsonb_build_object('valid', false, 'reason', 'not_found', 'discountMinor', 0, 'finalSubtotalMinor', subtotal_minor);
    END IF;
    ev := promotions.evaluate_coupon(c, subtotal_minor, order_currency);
    IF coalesce((ev->>'valid')::boolean, false) THEN
        disc := (ev->>'discountMinor')::bigint;
        SELECT * INTO camp FROM promotions.campaigns
        WHERE store_id = target_store AND coupon_id = c.id
        ORDER BY id DESC LIMIT 1;
        IF camp.id IS NOT NULL AND NOT promotions.campaign_available(camp, clock_timestamp()) THEN
            RETURN jsonb_build_object('valid', false, 'reason', 'campaign_unavailable', 'discountMinor', 0, 'finalSubtotalMinor', subtotal_minor);
        END IF;
        IF camp.id IS NOT NULL AND camp.budget_cap_minor IS NOT NULL THEN
            IF camp.budget_currency <> norm_curr OR camp.spent_minor >= camp.budget_cap_minor OR camp.spent_minor + disc > camp.budget_cap_minor THEN
                RETURN jsonb_build_object('valid', false, 'reason', 'campaign_budget_exhausted', 'discountMinor', 0, 'finalSubtotalMinor', subtotal_minor);
            END IF;
        END IF;
    END IF;
    RETURN ev;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.validate_store_coupon(target_store bigint, coupon_code text, subtotal_minor bigint, order_currency text) FROM PUBLIC;
