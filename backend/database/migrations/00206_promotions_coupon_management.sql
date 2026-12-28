-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION promotions.coupon_json(c promotions.coupons) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION promotions.coupon_json(c promotions.coupons) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.create_store_coupon(subject uuid, target_store bigint, coupon_code text, coupon_title text, d_type text, d_value bigint, d_currency text, min_sub bigint, max_red integer, is_active boolean, s_at timestamp with time zone, e_at timestamp with time zone) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
    IF NOT promotions.valid_coupon_terms(norm_code,norm_title,d_type,d_value,norm_currency,min_sub,max_red,s_at,e_at) THEN
        RAISE EXCEPTION 'invalid coupon terms' USING ERRCODE = '22023';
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
REVOKE ALL ON FUNCTION promotions.create_store_coupon(subject uuid, target_store bigint, coupon_code text, coupon_title text, d_type text, d_value bigint, d_currency text, min_sub bigint, max_red integer, is_active boolean, s_at timestamp with time zone, e_at timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.create_store_coupon(subject uuid, target_store bigint, coupon_code text, coupon_title text, d_type text, d_value bigint, d_currency text, min_sub bigint, max_red integer, is_active boolean, s_at timestamp with time zone, e_at timestamp with time zone) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.evaluate_coupon(c promotions.coupons, subtotal_minor bigint, order_currency text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    norm_currency text;
    now_ts timestamptz := statement_timestamp();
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
REVOKE ALL ON FUNCTION promotions.evaluate_coupon(c promotions.coupons, subtotal_minor bigint, order_currency text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.list_store_coupons(subject uuid, target_store bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION promotions.list_store_coupons(subject uuid, target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.list_store_coupons(subject uuid, target_store bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.operator_list_coupons() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(
        promotions.coupon_json(c) || jsonb_build_object('storeName', s.name)
        ORDER BY c.id DESC
    ), '[]'::jsonb)
    FROM promotions.coupons c
    JOIN merchants.stores s ON s.id = c.store_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.operator_list_coupons() FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.operator_list_coupons() TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.owns_store(subject uuid, target_store bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT EXISTS (
        SELECT 1 FROM merchants.store_owners so
        JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
        JOIN identity.identity_links l ON l.person_id = m.person_id
        JOIN identity.store_access_grants g ON g.person_id = m.person_id AND g.store_id = so.store_id AND g.revoked_at IS NULL
        WHERE so.store_id = target_store AND l.provider_subject = subject
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.owns_store(subject uuid, target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.percent_discount_minor(subtotal bigint, bps bigint) RETURNS bigint
    LANGUAGE sql IMMUTABLE STRICT
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT div(subtotal::numeric * bps::numeric, 10000)::bigint;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.percent_discount_minor(subtotal bigint, bps bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.preview_store_coupon(subject uuid, target_store bigint, code text, title text, kind text, value bigint, currency text, minimum bigint, maximum integer, active boolean, starts timestamp with time zone, expires timestamp with time zone, subtotal bigint, order_currency text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE c promotions.coupons;
BEGIN
 IF NOT promotions.owns_store(subject,target_store) THEN RETURN NULL; END IF;
 code:=upper(btrim(coalesce(code,''))); title:=btrim(coalesce(title,''));
 currency:=CASE WHEN kind='fixed_minor' THEN upper(btrim(coalesce(currency,''))) ELSE NULL END;
 IF active IS NULL OR NOT promotions.valid_coupon_terms(code,title,kind,value,currency,minimum,maximum,starts,expires)
  OR subtotal IS NULL OR subtotal NOT BETWEEN 1 AND 9007199254740991
  OR order_currency IS NULL OR order_currency !~ '^[A-Z]{3}$' THEN RETURN '400'::jsonb; END IF;
 IF EXISTS(SELECT FROM promotions.coupons p WHERE p.store_id=target_store AND p.code=preview_store_coupon.code) THEN
  RETURN '409'::jsonb;
 END IF;
 IF NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=target_store) THEN
  RETURN jsonb_build_object('valid',false,'reason','store_unavailable','discountMinor',0,'finalSubtotalMinor',subtotal);
 END IF;
 c.code:=code; c.title:=title; c.discount_type:=kind; c.discount_value:=value; c.currency:=currency;
 c.min_subtotal_minor:=minimum; c.max_redemptions:=maximum; c.redeemed_count:=0;
 c.funding_source:='merchant'; c.active:=active; c.starts_at:=starts; c.expires_at:=expires;
 RETURN promotions.evaluate_coupon(c,subtotal,order_currency);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.preview_store_coupon(subject uuid, target_store bigint, code text, title text, kind text, value bigint, currency text, minimum bigint, maximum integer, active boolean, starts timestamp with time zone, expires timestamp with time zone, subtotal bigint, order_currency text) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.preview_store_coupon(subject uuid, target_store bigint, code text, title text, kind text, value bigint, currency text, minimum bigint, maximum integer, active boolean, starts timestamp with time zone, expires timestamp with time zone, subtotal bigint, order_currency text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.set_store_coupon_active(subject uuid, target_store bigint, coupon_id bigint, expected_revision bigint, next_active boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION promotions.set_store_coupon_active(subject uuid, target_store bigint, coupon_id bigint, expected_revision bigint, next_active boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.set_store_coupon_active(subject uuid, target_store bigint, coupon_id bigint, expected_revision bigint, next_active boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.set_store_coupon_schedule(subject uuid, target_store bigint, coupon_id bigint, expected_revision bigint, starts_at timestamp with time zone, expires_at timestamp with time zone) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE c promotions.coupons%ROWTYPE;
BEGIN
 IF NOT promotions.owns_store(subject,target_store) THEN RETURN NULL; END IF;
 IF expected_revision IS NULL OR expected_revision<1 OR
  (starts_at IS NOT NULL AND NOT isfinite(starts_at)) OR
  (expires_at IS NOT NULL AND (NOT isfinite(expires_at) OR expires_at<=clock_timestamp())) OR
  (starts_at IS NOT NULL AND expires_at IS NOT NULL AND expires_at<=starts_at)
 THEN RAISE EXCEPTION 'invalid coupon schedule' USING ERRCODE='22023'; END IF;
 SELECT * INTO c FROM promotions.coupons WHERE id=coupon_id AND store_id=target_store FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF c.revision<>expected_revision OR EXISTS(SELECT FROM promotions.order_redemptions r WHERE r.coupon_id=c.id)
 THEN RAISE EXCEPTION 'coupon schedule conflict' USING ERRCODE='40001'; END IF;
 IF expires_at IS NOT NULL AND expires_at<=clock_timestamp() THEN
  RAISE EXCEPTION 'coupon schedule expired' USING ERRCODE='22023';
 END IF;
 UPDATE promotions.coupons p SET starts_at=set_store_coupon_schedule.starts_at,
  expires_at=set_store_coupon_schedule.expires_at,revision=p.revision+1,updated_at=clock_timestamp()
 WHERE p.id=c.id RETURNING p.* INTO c;
 RETURN promotions.coupon_json(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.set_store_coupon_schedule(subject uuid, target_store bigint, coupon_id bigint, expected_revision bigint, starts_at timestamp with time zone, expires_at timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.set_store_coupon_schedule(subject uuid, target_store bigint, coupon_id bigint, expected_revision bigint, starts_at timestamp with time zone, expires_at timestamp with time zone) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.valid_coupon_terms(code text, title text, kind text, value bigint, currency text, minimum bigint, maximum integer, starts timestamp with time zone, expires timestamp with time zone) RETURNS boolean
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $_$
 SELECT coalesce(char_length(code) BETWEEN 3 AND 32 AND code ~ '^[A-Z0-9_-]+$'
  AND char_length(title) BETWEEN 1 AND 80 AND title !~ '[[:cntrl:]]'
  AND kind IN ('fixed_minor','percent_bps') AND value>0 AND value<=9007199254740991
  AND ((kind='fixed_minor' AND currency ~ '^[A-Z]{3}$') OR (kind='percent_bps' AND currency IS NULL AND value<=10000))
  AND minimum BETWEEN 0 AND 9007199254740991 AND (maximum IS NULL OR maximum>0)
  AND (starts IS NULL OR expires IS NULL OR expires>starts),false);
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.valid_coupon_terms(code text, title text, kind text, value bigint, currency text, minimum bigint, maximum integer, starts timestamp with time zone, expires timestamp with time zone) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.validate_store_coupon(target_store bigint, coupon_code text, subtotal_minor bigint, order_currency text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE c promotions.coupons;
BEGIN
 IF subtotal_minor IS NULL OR subtotal_minor<0 OR upper(btrim(coalesce(order_currency,''))) !~ '^[A-Z]{3}$' THEN
  RETURN jsonb_build_object('valid',false,'reason','invalid_subtotal','discountMinor',0,'finalSubtotalMinor',coalesce(subtotal_minor,0));
 END IF;
 IF NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=target_store) THEN
  RETURN jsonb_build_object('valid',false,'reason','store_unavailable','discountMinor',0,'finalSubtotalMinor',subtotal_minor);
 END IF;
 SELECT * INTO c FROM promotions.coupons WHERE store_id=target_store AND code=upper(btrim(coalesce(coupon_code,'')));
 IF NOT FOUND THEN
  RETURN jsonb_build_object('valid',false,'reason','not_found','discountMinor',0,'finalSubtotalMinor',subtotal_minor);
 END IF;
 RETURN promotions.evaluate_coupon(c,subtotal_minor,order_currency);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.validate_store_coupon(target_store bigint, coupon_code text, subtotal_minor bigint, order_currency text) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.validate_store_coupon(target_store bigint, coupon_code text, subtotal_minor bigint, order_currency text) TO scope_runtime;
