-- +goose Up
CREATE TABLE promotions.order_redemptions (
    order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
    coupon_id bigint NOT NULL REFERENCES promotions.coupons(id),
    store_id bigint NOT NULL REFERENCES merchants.stores(id),
    code text NOT NULL CHECK (code = upper(btrim(code)) AND char_length(code) BETWEEN 3 AND 32),
    title text NOT NULL CHECK (title = btrim(title) AND char_length(title) BETWEEN 1 AND 80),
    funding_source text NOT NULL DEFAULT 'merchant' CHECK (funding_source = 'merchant'),
    discount_type text NOT NULL CHECK (discount_type IN ('fixed_minor', 'percent_bps')),
    discount_value bigint NOT NULL CHECK (discount_value > 0),
    currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    subtotal_minor bigint NOT NULL CHECK (subtotal_minor >= 0),
    discount_minor bigint NOT NULL CHECK (discount_minor >= 0 AND discount_minor <= subtotal_minor),
    final_total_minor bigint NOT NULL CHECK (final_total_minor = subtotal_minor - discount_minor),
    redeemed_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX order_redemptions_coupon_idx ON promotions.order_redemptions(coupon_id, redeemed_at DESC);
REVOKE ALL ON TABLE promotions.order_redemptions FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.redemption_json(r promotions.order_redemptions)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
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
REVOKE ALL ON FUNCTION promotions.redemption_json(promotions.order_redemptions) FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.order_redemption_for_customer(subject uuid, target_order bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT promotions.redemption_json(r)
    FROM promotions.order_redemptions r
    JOIN commerce.orders o ON o.id = r.order_id
    JOIN identity.identity_links l ON l.person_id = o.customer_person_id
    WHERE r.order_id = target_order AND l.provider_subject = subject;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.order_redemption_for_customer(uuid, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION promotions.order_redemption_for_customer(uuid, bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.order_redemption_for_store(subject uuid, target_store bigint, target_order bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT promotions.redemption_json(r)
    FROM promotions.order_redemptions r
    WHERE r.order_id = target_order
      AND r.store_id = target_store
      AND promotions.owns_store(subject, target_store);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.order_redemption_for_store(uuid, bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION promotions.order_redemption_for_store(uuid, bigint, bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.redeem_order_coupon(
    target_store bigint,
    coupon_code text,
    target_order bigint
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    norm_code text;
    c promotions.coupons;
    ord commerce.orders;
    now_ts timestamptz := clock_timestamp();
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
        discount := least((ord.total_minor * c.discount_value) / 10000, ord.total_minor);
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
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.redeem_order_coupon(bigint, text, bigint) FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.create_order_with_coupon(
    subject uuid,
    target_store bigint,
    request_key uuid,
    item_ids bigint[],
    quantities integer[],
    handover_method text,
    service_area_id bigint,
    delivery_address text,
    recipient_name text,
    requested_source text,
    pickup_branch uuid,
    pickup_revision bigint,
    coupon_code text
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    norm_code text;
    existing_order bigint;
    existing_code text;
    result bigint;
BEGIN
    IF coupon_code IS NOT NULL THEN
        norm_code := upper(btrim(coupon_code));
        IF char_length(norm_code) NOT BETWEEN 3 AND 32 OR norm_code !~ '^[A-Z0-9_-]+$' THEN
            RETURN -2;
        END IF;
    END IF;
    PERFORM 1 FROM identity.identity_links l JOIN identity.people p ON p.id = l.person_id
    WHERE l.provider_subject = subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN
        RETURN -4;
    END IF;
    existing_order := commerce.customer_order_request(subject, request_key);
    IF existing_order > 0 THEN
        SELECT r.code INTO existing_code FROM promotions.order_redemptions r WHERE r.order_id = existing_order;
        IF existing_code IS DISTINCT FROM norm_code THEN
            RETURN -1;
        END IF;
    END IF;
    result := commerce.create_order_with_pickup(
        subject, target_store, request_key, item_ids, quantities,
        handover_method, service_area_id, delivery_address, recipient_name,
        requested_source, pickup_branch, pickup_revision
    );
    IF result > 0 AND existing_order <= 0 AND norm_code IS NOT NULL THEN
        PERFORM promotions.redeem_order_coupon(target_store, norm_code, result);
    END IF;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_with_coupon(uuid, bigint, uuid, bigint[], integer[], text, bigint, text, text, text, uuid, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.create_order_with_coupon(uuid, bigint, uuid, bigint[], integer[], text, bigint, text, text, text, uuid, bigint, text) TO scope_runtime;

-- +goose Down
-- Forward recovery preserves coupon redemption history.
