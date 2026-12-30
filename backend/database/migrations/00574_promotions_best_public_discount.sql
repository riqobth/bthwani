-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION promotions.evaluate_coupon_at(c promotions.coupons, subtotal_minor bigint, order_currency text, at_time timestamptz) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    norm_currency text;
    now_ts timestamptz := at_time;
    discount bigint := 0;
BEGIN
    norm_currency := upper(btrim(coalesce(order_currency, '')));
    IF subtotal_minor IS NULL OR subtotal_minor < 0 OR norm_currency !~ '^[A-Z]{3}$' THEN
        RETURN jsonb_build_object('valid', false, 'reason', 'invalid_subtotal', 'discountMinor', 0, 'finalSubtotalMinor', coalesce(subtotal_minor, 0));
    END IF;
    IF NOT c.active THEN
        RETURN jsonb_build_object('valid', false, 'reason', 'inactive', 'discountMinor', 0, 'finalSubtotalMinor', subtotal_minor);
    END IF;
    IF c.starts_at IS NOT NULL AND now_ts < c.starts_at THEN
        RETURN jsonb_build_object('valid', false, 'reason', 'not_started', 'discountMinor', 0, 'finalSubtotalMinor', subtotal_minor);
    END IF;
    IF c.expires_at IS NOT NULL AND now_ts >= c.expires_at THEN
        RETURN jsonb_build_object('valid', false, 'reason', 'expired', 'discountMinor', 0, 'finalSubtotalMinor', subtotal_minor);
    END IF;
    IF c.max_redemptions IS NOT NULL AND c.redeemed_count >= c.max_redemptions THEN
        RETURN jsonb_build_object('valid', false, 'reason', 'limit_reached', 'discountMinor', 0, 'finalSubtotalMinor', subtotal_minor);
    END IF;
    IF c.discount_type = 'fixed_minor' AND c.currency <> norm_currency THEN
        RETURN jsonb_build_object('valid', false, 'reason', 'currency_mismatch', 'discountMinor', 0, 'finalSubtotalMinor', subtotal_minor);
    END IF;
    IF subtotal_minor < c.min_subtotal_minor THEN
        RETURN jsonb_build_object('valid', false, 'reason', 'min_subtotal_not_met', 'discountMinor', 0, 'finalSubtotalMinor', subtotal_minor);
    END IF;
    IF c.discount_type = 'fixed_minor' THEN
        discount := least(c.discount_value, subtotal_minor);
    ELSE
        discount := least(promotions.percent_discount_minor(subtotal_minor, c.discount_value), subtotal_minor);
    END IF;
    RETURN jsonb_build_object(
        'valid', true,
        'reason', NULL,
        'code', c.code,
        'title', c.title,
        'fundingSource', c.funding_source,
        'discountType', c.discount_type,
        'discountValue', c.discount_value,
        'discountMinor', discount,
        'finalSubtotalMinor', subtotal_minor - discount
    );
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.evaluate_coupon_at(c promotions.coupons, subtotal_minor bigint, order_currency text, at_time timestamptz) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.evaluate_coupon(c promotions.coupons, subtotal_minor bigint, order_currency text) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT promotions.evaluate_coupon_at(c,subtotal_minor,order_currency,statement_timestamp());
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.evaluate_coupon(c promotions.coupons, subtotal_minor bigint, order_currency text) FROM PUBLIC;

-- The caller supplies the goods subtotal before delivery fees. Only published
-- campaigns participate. Rank the complete eligible set before selecting one.
-- +goose StatementBegin
CREATE FUNCTION promotions.best_public_discount(target_store bigint, subtotal_minor bigint, curr text, at_time timestamptz) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('campaignId',c.id,'code',k.code,'title',k.title,
  'fundingSource',k.funding_source,'discountMinor',(e.result->>'discountMinor')::bigint,
  'finalSubtotalMinor',(e.result->>'finalSubtotalMinor')::bigint)
 FROM promotions.campaigns c
 JOIN promotions.coupons k ON k.id=c.coupon_id AND k.store_id=c.store_id
 CROSS JOIN LATERAL (SELECT promotions.evaluate_coupon_at(k,subtotal_minor,curr,at_time) AS result) e
 WHERE c.store_id=target_store AND promotions.campaign_available(c,at_time)
  AND e.result->>'valid'='true' AND (e.result->>'discountMinor')::bigint>0
  AND (c.budget_cap_minor IS NULL OR
   (c.budget_currency=curr AND (e.result->>'discountMinor')::bigint<=c.budget_cap_minor-c.spent_minor))
 ORDER BY (e.result->>'discountMinor')::bigint DESC,c.id ASC LIMIT 1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.best_public_discount(target_store bigint, subtotal_minor bigint, curr text, at_time timestamptz) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.public_discount_quote(target_store bigint, subtotal_minor bigint, curr text) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE chosen jsonb;
BEGIN
 IF subtotal_minor IS NULL OR subtotal_minor NOT BETWEEN 0 AND 9007199254740991 OR curr IS NULL OR curr !~ '^[A-Z]{3}$'
 THEN RETURN '400'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=target_store) THEN RETURN '404'::jsonb; END IF;
 chosen:=promotions.best_public_discount(target_store,subtotal_minor,curr,clock_timestamp());
 RETURN jsonb_build_object('discount',chosen,'finalSubtotalMinor',coalesce((chosen->>'finalSubtotalMinor')::bigint,subtotal_minor));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.public_discount_quote(target_store bigint, subtotal_minor bigint, curr text) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.public_discount_quote(target_store bigint, subtotal_minor bigint, curr text) TO scope_runtime;

-- Explicit entry is reserved for private coupons. Public campaign codes are
-- selected by the automatic quote and cannot override its ranking or budget.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.validate_store_coupon(target_store bigint, coupon_code text, subtotal_minor bigint, order_currency text) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE c promotions.coupons;
BEGIN
 IF subtotal_minor IS NULL OR subtotal_minor<0 OR order_currency IS NULL OR order_currency !~ '^[A-Z]{3}$' THEN
  RETURN jsonb_build_object('valid',false,'reason','invalid_subtotal','discountMinor',0,'finalSubtotalMinor',coalesce(subtotal_minor,0)); END IF;
 IF NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=target_store) THEN
  RETURN jsonb_build_object('valid',false,'reason','store_unavailable','discountMinor',0,'finalSubtotalMinor',subtotal_minor); END IF;
 SELECT * INTO c FROM promotions.coupons WHERE store_id=target_store AND code=upper(btrim(coalesce(coupon_code,'')));
 IF NOT FOUND THEN RETURN jsonb_build_object('valid',false,'reason','not_found','discountMinor',0,'finalSubtotalMinor',subtotal_minor); END IF;
 IF EXISTS(SELECT FROM promotions.campaigns WHERE store_id=target_store AND coupon_id=c.id) THEN
  RETURN jsonb_build_object('valid',false,'reason','public_automatic','discountMinor',0,'finalSubtotalMinor',subtotal_minor); END IF;
 RETURN promotions.evaluate_coupon_at(c,subtotal_minor,order_currency,statement_timestamp());
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.validate_store_coupon(target_store bigint, coupon_code text, subtotal_minor bigint, order_currency text) FROM PUBLIC;
