-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION promotions.valid_coupon_terms(code text,title text,kind text,value bigint,currency text,
 minimum bigint,maximum integer,starts timestamptz,expires timestamptz) RETURNS boolean
LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $$
 SELECT coalesce(char_length(code) BETWEEN 3 AND 32 AND code ~ '^[A-Z0-9_-]+$'
  AND char_length(title) BETWEEN 1 AND 80 AND title !~ '[[:cntrl:]]'
  AND kind IN ('fixed_minor','percent_bps') AND value>0 AND value<=9007199254740991
  AND ((kind='fixed_minor' AND currency ~ '^[A-Z]{3}$') OR (kind='percent_bps' AND currency IS NULL AND value<=10000))
  AND minimum BETWEEN 0 AND 9007199254740991 AND (maximum IS NULL OR maximum>0)
  AND (starts IS NULL OR expires IS NULL OR expires>starts),false);
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION promotions.evaluate_coupon(
    c promotions.coupons,
    subtotal_minor bigint,
    order_currency text
)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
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
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.validate_store_coupon(
 target_store bigint,coupon_code text,subtotal_minor bigint,order_currency text
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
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
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.create_store_coupon(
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
-- +goose StatementBegin
CREATE FUNCTION promotions.preview_store_coupon(subject uuid,target_store bigint,code text,title text,kind text,
 value bigint,currency text,minimum bigint,maximum integer,active boolean,starts timestamptz,expires timestamptz,
 subtotal bigint,order_currency text) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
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
 IF NOT EXISTS(SELECT FROM merchants.direct_stores WHERE id=target_store) THEN
  RETURN jsonb_build_object('valid',false,'reason','store_unavailable','discountMinor',0,'finalSubtotalMinor',subtotal);
 END IF;
 c.code:=code; c.title:=title; c.discount_type:=kind; c.discount_value:=value; c.currency:=currency;
 c.min_subtotal_minor:=minimum; c.max_redemptions:=maximum; c.redeemed_count:=0;
 c.funding_source:='merchant'; c.active:=active; c.starts_at:=starts; c.expires_at:=expires;
 RETURN promotions.evaluate_coupon(c,subtotal,order_currency);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.valid_coupon_terms(text,text,text,bigint,text,bigint,integer,timestamptz,timestamptz),
 promotions.evaluate_coupon(promotions.coupons,bigint,text),
 promotions.preview_store_coupon(uuid,bigint,text,text,text,bigint,text,bigint,integer,boolean,timestamptz,timestamptz,bigint,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION promotions.preview_store_coupon(uuid,bigint,text,text,text,bigint,text,bigint,integer,boolean,timestamptz,timestamptz,bigint,text) TO scope_runtime;
-- +goose Down
-- Forward-only.
