-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION promotions.order_redemption_for_customer(subject uuid, target_order bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT promotions.redemption_json(r)
    FROM promotions.order_redemptions r
    JOIN commerce.orders o ON o.id = r.order_id
    JOIN identity.identity_links l ON l.person_id = o.customer_person_id
    WHERE r.order_id = target_order AND l.provider_subject = subject;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.order_redemption_for_customer(subject uuid, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.order_redemption_for_customer(subject uuid, target_order bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.order_redemption_for_store(subject uuid, target_store bigint, target_order bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT promotions.redemption_json(r)
    FROM promotions.order_redemptions r
    WHERE r.order_id = target_order
      AND r.store_id = target_store
      AND promotions.owns_store(subject, target_store);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.order_redemption_for_store(subject uuid, target_store bigint, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.order_redemption_for_store(subject uuid, target_store bigint, target_order bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.redeem_order_coupon(target_store bigint, coupon_code text, target_order bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    norm_code text;
    c promotions.coupons;
    ord commerce.orders;
    now_ts timestamptz;
    discount bigint := 0;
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
    now_ts := clock_timestamp();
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
    UPDATE promotions.coupons
    SET redeemed_count = redeemed_count + 1,
        revision = revision + 1,
        updated_at = now_ts
    WHERE id = c.id;
    INSERT INTO promotions.order_redemptions (
        order_id, coupon_id, store_id, code, title, funding_source,
        discount_type, discount_value, currency,
        subtotal_minor, discount_minor, final_total_minor, redeemed_at
    ) VALUES (
        ord.id, c.id, ord.store_id, c.code, c.title, c.funding_source,
        c.discount_type, c.discount_value, ord.currency,
        ord.total_minor, discount, ord.total_minor - discount, now_ts
    );
    UPDATE commerce.orders
    SET total_minor = ord.total_minor - discount
    WHERE id = ord.id;
    RETURN discount;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.redeem_order_coupon(target_store bigint, coupon_code text, target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.redemption_json(r promotions.order_redemptions) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'code', r.code,
        'title', r.title,
        'fundingSource', r.funding_source,
        'discountType', r.discount_type,
        'discountValue', r.discount_value,
        'subtotalMinor', r.subtotal_minor,
        'discountMinor', r.discount_minor,
        'finalTotalMinor', r.final_total_minor
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.redemption_json(r promotions.order_redemptions) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.release_order_coupon(target_order bigint) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    redemption promotions.order_redemptions;
    now_ts timestamptz := clock_timestamp();
BEGIN
    SELECT * INTO redemption
    FROM promotions.order_redemptions
    WHERE order_id = target_order AND released_at IS NULL
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN false;
    END IF;
    UPDATE promotions.order_redemptions
    SET released_at = now_ts
    WHERE order_id = target_order;
    UPDATE promotions.coupons
    SET redeemed_count = greatest(0, redeemed_count - 1),
        revision = revision + 1,
        updated_at = now_ts
    WHERE id = redemption.coupon_id;
    RETURN true;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.release_order_coupon(target_order bigint) FROM PUBLIC;
