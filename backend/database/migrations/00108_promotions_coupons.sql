-- +goose Up
CREATE SCHEMA promotions;
REVOKE ALL ON SCHEMA promotions FROM PUBLIC;
GRANT USAGE ON SCHEMA promotions TO scope_runtime;

CREATE TABLE promotions.coupons (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    store_id bigint NOT NULL REFERENCES merchants.stores(id),
    code text NOT NULL CHECK (code = upper(btrim(code)) AND char_length(code) BETWEEN 3 AND 32 AND code ~ '^[A-Z0-9_-]+$'),
    title text NOT NULL CHECK (title = btrim(title) AND char_length(title) BETWEEN 1 AND 80 AND title !~ '[[:cntrl:]]'),
    discount_type text NOT NULL CHECK (discount_type IN ('fixed_minor', 'percent_bps')),
    discount_value bigint NOT NULL CHECK (discount_value > 0),
    currency text CHECK (currency ~ '^[A-Z]{3}$'),
    min_subtotal_minor bigint NOT NULL DEFAULT 0 CHECK (min_subtotal_minor >= 0),
    max_redemptions integer CHECK (max_redemptions IS NULL OR max_redemptions > 0),
    redeemed_count integer NOT NULL DEFAULT 0 CHECK (redeemed_count >= 0 AND (max_redemptions IS NULL OR redeemed_count <= max_redemptions)),
    funding_source text NOT NULL DEFAULT 'merchant' CHECK (funding_source = 'merchant'),
    active boolean NOT NULL DEFAULT true,
    starts_at timestamptz,
    expires_at timestamptz,
    revision bigint NOT NULL DEFAULT 1 CHECK (revision >= 1),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (store_id, code),
    CHECK ((discount_type = 'fixed_minor' AND currency IS NOT NULL) OR (discount_type = 'percent_bps' AND currency IS NULL AND discount_value <= 10000)),
    CHECK (starts_at IS NULL OR expires_at IS NULL OR expires_at > starts_at)
);
CREATE INDEX coupons_store_idx ON promotions.coupons(store_id, id DESC);
REVOKE ALL ON ALL TABLES IN SCHEMA promotions FROM PUBLIC, scope_runtime;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA promotions FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.owns_store(subject uuid, target_store bigint)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT EXISTS (
        SELECT 1 FROM merchants.store_owners so
        JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
        JOIN identity.identity_links l ON l.person_id = m.person_id
        JOIN identity.store_access_grants g ON g.person_id = m.person_id AND g.store_id = so.store_id AND g.revoked_at IS NULL
        WHERE so.store_id = target_store AND l.provider_subject = subject
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.owns_store(uuid, bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.coupon_json(c promotions.coupons)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
    SELECT jsonb_build_object(
        'id', c.id,
        'storeId', c.store_id,
        'code', c.code,
        'title', c.title,
        'discountType', c.discount_type,
        'discountValue', c.discount_value,
        'currency', c.currency,
        'minSubtotalMinor', c.min_subtotal_minor,
        'maxRedemptions', c.max_redemptions,
        'redeemedCount', c.redeemed_count,
        'fundingSource', c.funding_source,
        'active', c.active,
        'startsAt', c.starts_at,
        'expiresAt', c.expires_at,
        'revision', c.revision,
        'createdAt', c.created_at,
        'updatedAt', c.updated_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.coupon_json(promotions.coupons) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.list_store_coupons(subject uuid, target_store bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
BEGIN
    IF NOT promotions.owns_store(subject, target_store) THEN
        RETURN NULL;
    END IF;
    RETURN coalesce((
        SELECT jsonb_agg(promotions.coupon_json(c) ORDER BY c.id DESC)
        FROM promotions.coupons c
        WHERE c.store_id = target_store
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.list_store_coupons(uuid, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION promotions.list_store_coupons(uuid, bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.create_store_coupon(
    subject uuid,
    target_store bigint,
    coupon_code text,
    coupon_title text,
    d_type text,
    d_value bigint,
    d_currency text,
    min_sub bigint,
    max_red integer,
    is_active boolean,
    s_at timestamptz,
    e_at timestamptz
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    norm_code text;
    norm_title text;
    norm_currency text;
    created promotions.coupons;
BEGIN
    IF NOT promotions.owns_store(subject, target_store) THEN
        RETURN NULL;
    END IF;
    norm_code := upper(btrim(coalesce(coupon_code, '')));
    norm_title := btrim(coalesce(coupon_title, ''));
    norm_currency := CASE WHEN d_type = 'fixed_minor' THEN upper(btrim(coalesce(d_currency, ''))) ELSE NULL END;
    IF char_length(norm_code) NOT BETWEEN 3 AND 32 OR norm_code !~ '^[A-Z0-9_-]+$' THEN
        RAISE EXCEPTION 'invalid coupon code' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_title) NOT BETWEEN 1 AND 80 OR norm_title ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid coupon title' USING ERRCODE = '22023';
    END IF;
    IF d_type NOT IN ('fixed_minor', 'percent_bps') OR d_value IS NULL OR d_value <= 0 THEN
        RAISE EXCEPTION 'invalid coupon discount' USING ERRCODE = '22023';
    END IF;
    IF d_type = 'percent_bps' AND d_value > 10000 THEN
        RAISE EXCEPTION 'percent discount exceeds 10000 bps' USING ERRCODE = '22023';
    END IF;
    IF d_type = 'fixed_minor' AND (norm_currency IS NULL OR norm_currency !~ '^[A-Z]{3}$') THEN
        RAISE EXCEPTION 'currency required for fixed discount' USING ERRCODE = '22023';
    END IF;
    IF min_sub IS NULL OR min_sub < 0 THEN
        RAISE EXCEPTION 'invalid min subtotal' USING ERRCODE = '22023';
    END IF;
    IF max_red IS NOT NULL AND max_red <= 0 THEN
        RAISE EXCEPTION 'invalid max redemptions' USING ERRCODE = '22023';
    END IF;
    IF s_at IS NOT NULL AND e_at IS NOT NULL AND e_at <= s_at THEN
        RAISE EXCEPTION 'invalid coupon window' USING ERRCODE = '22023';
    END IF;
    INSERT INTO promotions.coupons (
        store_id, code, title, discount_type, discount_value, currency,
        min_subtotal_minor, max_redemptions, active, starts_at, expires_at
    ) VALUES (
        target_store, norm_code, norm_title, d_type, d_value, norm_currency,
        min_sub, max_red, coalesce(is_active, true), s_at, e_at
    ) RETURNING * INTO created;
    RETURN promotions.coupon_json(created);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.create_store_coupon(uuid, bigint, text, text, text, bigint, text, bigint, integer, boolean, timestamptz, timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION promotions.create_store_coupon(uuid, bigint, text, text, text, bigint, text, bigint, integer, boolean, timestamptz, timestamptz) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.set_store_coupon_active(
    subject uuid,
    target_store bigint,
    coupon_id bigint,
    expected_revision bigint,
    next_active boolean
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    current_row promotions.coupons;
BEGIN
    IF NOT promotions.owns_store(subject, target_store) THEN
        RETURN NULL;
    END IF;
    SELECT * INTO current_row
    FROM promotions.coupons c
    WHERE c.id = coupon_id AND c.store_id = target_store
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF current_row.revision <> expected_revision THEN
        RAISE EXCEPTION 'coupon revision conflict' USING ERRCODE = '40001';
    END IF;
    UPDATE promotions.coupons
    SET active = coalesce(next_active, false),
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE id = coupon_id
    RETURNING * INTO current_row;
    RETURN promotions.coupon_json(current_row);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.set_store_coupon_active(uuid, bigint, bigint, bigint, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION promotions.set_store_coupon_active(uuid, bigint, bigint, bigint, boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.validate_store_coupon(
    target_store bigint,
    coupon_code text,
    subtotal_minor bigint,
    order_currency text
)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    norm_code text;
    norm_currency text;
    c promotions.coupons;
    now_ts timestamptz := statement_timestamp();
    discount bigint := 0;
BEGIN
    norm_code := upper(btrim(coalesce(coupon_code, '')));
    norm_currency := upper(btrim(coalesce(order_currency, '')));
    IF subtotal_minor IS NULL OR subtotal_minor < 0 OR norm_currency !~ '^[A-Z]{3}$' THEN
        RETURN jsonb_build_object('valid', false, 'reason', 'invalid_subtotal', 'discountMinor', 0, 'finalSubtotalMinor', coalesce(subtotal_minor, 0));
    END IF;
    IF NOT EXISTS (SELECT 1 FROM merchants.direct_stores ds WHERE ds.id = target_store) THEN
        RETURN jsonb_build_object('valid', false, 'reason', 'store_unavailable', 'discountMinor', 0, 'finalSubtotalMinor', subtotal_minor);
    END IF;
    SELECT * INTO c FROM promotions.coupons WHERE store_id = target_store AND code = norm_code;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('valid', false, 'reason', 'not_found', 'discountMinor', 0, 'finalSubtotalMinor', subtotal_minor);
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
        discount := least((subtotal_minor * c.discount_value) / 10000, subtotal_minor);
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
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.validate_store_coupon(bigint, text, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION promotions.validate_store_coupon(bigint, text, bigint, text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.operator_list_coupons()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT coalesce(jsonb_agg(
        promotions.coupon_json(c) || jsonb_build_object('storeName', s.name)
        ORDER BY c.id DESC
    ), '[]'::jsonb)
    FROM promotions.coupons c
    JOIN merchants.stores s ON s.id = c.store_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.operator_list_coupons() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION promotions.operator_list_coupons() TO scope_runtime;

-- +goose Down
-- Forward recovery preserves coupon history.
