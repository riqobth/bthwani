-- +goose Up
SET LOCAL check_function_bodies = off;
CREATE VIEW promotions.public_campaigns AS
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
           FROM merchants.published_stores m
          WHERE (m.id = c.store_id)))) AS marketplace
   FROM ((promotions.campaigns c
     JOIN merchants.direct_stores s ON ((s.id = c.store_id)))
     JOIN promotions.coupons k ON (((k.id = c.coupon_id) AND (k.store_id = c.store_id))))
  WHERE (c.enabled AND (c.starts_at <= statement_timestamp()) AND (c.ends_at > statement_timestamp()) AND k.active AND ((k.starts_at IS NULL) OR (k.starts_at <= statement_timestamp())) AND ((k.expires_at IS NULL) OR (k.expires_at > statement_timestamp())) AND ((k.max_redemptions IS NULL) OR (k.redeemed_count < k.max_redemptions)));

-- +goose StatementBegin
CREATE FUNCTION promotions.public_campaign_json(c promotions.public_campaigns) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',c.id,'storeId',c.store_id,'storeName',c.store_name,'title',c.title,
  'code',c.code,'discountType',c.discount_type,'discountValue',c.discount_value,'currency',c.currency,
  'minSubtotalMinor',c.min_subtotal_minor,'startsAt',c.starts_at,'endsAt',c.ends_at);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION promotions.public_campaign_page(before_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(promotions.public_campaign_json(x::promotions.public_campaigns) ORDER BY x.id DESC),'[]'::jsonb)
 FROM (SELECT * FROM promotions.public_campaigns c WHERE c.marketplace
  AND (before_id IS NULL OR before_id=0 OR c.id<before_id) ORDER BY c.id DESC LIMIT 25) x;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION promotions.public_store_campaigns(target_store bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',x.id,'storeId',x.store_id,'storeName',x.store_name,
  'title',x.title,'code',x.code,'endsAt',x.ends_at) ORDER BY x.id DESC),'[]'::jsonb)
 FROM (SELECT * FROM promotions.public_campaigns WHERE store_id=target_store ORDER BY id DESC LIMIT 12) x;
$$;
-- +goose StatementEnd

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

CREATE TABLE promotions.order_redemptions (
    order_id bigint NOT NULL,
    coupon_id bigint NOT NULL,
    store_id bigint NOT NULL,
    code text NOT NULL,
    title text NOT NULL,
    funding_source text DEFAULT 'merchant'::text NOT NULL,
    discount_type text NOT NULL,
    discount_value bigint NOT NULL,
    currency text NOT NULL,
    subtotal_minor bigint NOT NULL,
    discount_minor bigint NOT NULL,
    final_total_minor bigint NOT NULL,
    redeemed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    released_at timestamp with time zone,
    CONSTRAINT order_redemptions_check CHECK (((discount_minor >= 0) AND (discount_minor <= subtotal_minor))),
    CONSTRAINT order_redemptions_check1 CHECK ((final_total_minor = (subtotal_minor - discount_minor))),
    CONSTRAINT order_redemptions_code_check CHECK (((code = upper(btrim(code))) AND ((char_length(code) >= 3) AND (char_length(code) <= 32)))),
    CONSTRAINT order_redemptions_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT order_redemptions_discount_type_check CHECK ((discount_type = ANY (ARRAY['fixed_minor'::text, 'percent_bps'::text]))),
    CONSTRAINT order_redemptions_discount_value_check CHECK ((discount_value > 0)),
    CONSTRAINT order_redemptions_funding_source_check CHECK ((funding_source = 'merchant'::text)),
    CONSTRAINT order_redemptions_subtotal_minor_check CHECK ((subtotal_minor >= 0)),
    CONSTRAINT order_redemptions_title_check CHECK (((title = btrim(title)) AND ((char_length(title) >= 1) AND (char_length(title) <= 80))))
);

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

-- +goose StatementBegin
CREATE FUNCTION promotions.store_campaigns(subject uuid, target_store bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT CASE WHEN promotions.owns_store(subject,target_store) THEN coalesce((
        SELECT jsonb_agg(promotions.campaign_json(c) ORDER BY c.id DESC)
        FROM promotions.campaigns c WHERE c.store_id=target_store
    ),'[]'::jsonb) ELSE NULL END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION promotions.update_store_campaign(subject uuid, target_store bigint, target bigint, expected bigint, is_enabled boolean, opt_in boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE c promotions.campaigns;
BEGIN
    IF NOT promotions.owns_store(subject,target_store) THEN RETURN NULL; END IF;
    SELECT * INTO c FROM promotions.campaigns WHERE id=target AND store_id=target_store FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF expected IS NULL OR c.revision<>expected THEN
        RAISE EXCEPTION 'campaign revision conflict' USING ERRCODE='40001';
    END IF;
    IF is_enabled IS NULL OR opt_in IS NULL THEN RAISE EXCEPTION 'invalid state' USING ERRCODE='22023'; END IF;
    UPDATE promotions.campaigns SET enabled=is_enabled,platform_opt_in=opt_in,
        featured=featured AND opt_in,revision=revision+1 WHERE id=target RETURNING * INTO c;
    RETURN promotions.campaign_json(c);
END;
$$;
-- +goose StatementEnd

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
 IF NOT EXISTS(SELECT FROM merchants.direct_stores WHERE id=target_store) THEN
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
