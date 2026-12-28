-- +goose Up
SET LOCAL check_function_bodies = off;

ALTER TABLE promotions.campaigns
    ADD COLUMN budget_cap_minor bigint,
    ADD COLUMN budget_currency text,
    ADD COLUMN spent_minor bigint DEFAULT 0 NOT NULL,
    ADD COLUMN budget_exhausted_at timestamp with time zone,
    ADD CONSTRAINT campaigns_budget_cap_check CHECK ((budget_cap_minor IS NULL) OR (budget_cap_minor > 0)),
    ADD CONSTRAINT campaigns_budget_currency_check CHECK ((budget_currency IS NULL) OR (budget_currency ~ '^[A-Z]{3}$'::text)),
    ADD CONSTRAINT campaigns_budget_pair_check CHECK ((budget_cap_minor IS NULL) = (budget_currency IS NULL)),
    ADD CONSTRAINT campaigns_spent_minor_check CHECK (spent_minor >= 0);

ALTER TABLE promotions.order_redemptions
    ADD COLUMN campaign_id bigint REFERENCES promotions.campaigns(id);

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
  WHERE (c.enabled
    AND (c.starts_at <= statement_timestamp())
    AND (c.ends_at > statement_timestamp())
    AND ((c.budget_cap_minor IS NULL) OR (c.spent_minor < c.budget_cap_minor))
    AND k.active
    AND ((k.starts_at IS NULL) OR (k.starts_at <= statement_timestamp()))
    AND ((k.expires_at IS NULL) OR (k.expires_at > statement_timestamp()))
    AND ((k.max_redemptions IS NULL) OR (k.redeemed_count < k.max_redemptions)));

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.campaign_json(c promotions.campaigns) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', c.id,
        'storeId', c.store_id,
        'couponId', c.coupon_id,
        'title', c.title,
        'startsAt', c.starts_at,
        'endsAt', c.ends_at,
        'enabled', c.enabled,
        'platformOptIn', c.platform_opt_in,
        'featured', c.featured,
        'revision', c.revision,
        'spentMinor', c.spent_minor
    )
    || CASE WHEN c.budget_cap_minor IS NOT NULL
        THEN jsonb_build_object('budgetCapMinor', c.budget_cap_minor, 'budgetCurrency', c.budget_currency)
        ELSE '{}'::jsonb END
    || CASE WHEN c.budget_exhausted_at IS NOT NULL
        THEN jsonb_build_object('budgetExhaustedAt', c.budget_exhausted_at)
        ELSE '{}'::jsonb END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.campaign_json(c promotions.campaigns) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.create_campaign_with_budget(subject uuid, target_store bigint, target_coupon bigint, campaign_title text, starts timestamp with time zone, ends timestamp with time zone, opt_in boolean, budget_cap bigint, budget_curr text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    c promotions.campaigns;
    k promotions.coupons;
    norm_curr text;
BEGIN
    IF NOT promotions.owns_store(subject, target_store) THEN RETURN NULL; END IF;
    IF campaign_title IS NULL OR char_length(btrim(campaign_title)) NOT BETWEEN 1 AND 80
       OR btrim(campaign_title) ~ '[[:cntrl:]]' OR starts IS NULL OR ends IS NULL OR ends <= starts THEN
        RAISE EXCEPTION 'invalid campaign' USING ERRCODE = '22023';
    END IF;
    IF (budget_cap IS NULL) <> (budget_curr IS NULL) THEN
        RAISE EXCEPTION 'invalid campaign budget' USING ERRCODE = '22023';
    END IF;
    IF budget_cap IS NOT NULL THEN
        norm_curr := upper(btrim(budget_curr));
        IF budget_cap <= 0 OR norm_curr !~ '^[A-Z]{3}$' THEN
            RAISE EXCEPTION 'invalid campaign budget' USING ERRCODE = '22023';
        END IF;
    END IF;
    SELECT * INTO k FROM promotions.coupons WHERE id = target_coupon AND store_id = target_store FOR SHARE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF budget_cap IS NOT NULL AND k.discount_type = 'fixed_minor' AND k.currency <> norm_curr THEN
        RAISE EXCEPTION 'campaign budget currency mismatch' USING ERRCODE = '22023';
    END IF;
    IF NOT k.active OR (k.max_redemptions IS NOT NULL AND k.redeemed_count >= k.max_redemptions)
       OR greatest(starts, coalesce(k.starts_at, starts), clock_timestamp()) >= least(ends, coalesce(k.expires_at, ends)) THEN
        RAISE EXCEPTION 'no usable coupon window' USING ERRCODE = '22023';
    END IF;
    INSERT INTO promotions.campaigns(store_id, coupon_id, title, starts_at, ends_at, platform_opt_in, budget_cap_minor, budget_currency)
    VALUES (target_store, target_coupon, btrim(campaign_title), starts, ends, coalesce(opt_in, false), budget_cap, norm_curr)
    RETURNING * INTO c;
    RETURN promotions.campaign_json(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.create_campaign_with_budget(subject uuid, target_store bigint, target_coupon bigint, campaign_title text, starts timestamp with time zone, ends timestamp with time zone, opt_in boolean, budget_cap bigint, budget_curr text) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.create_campaign_with_budget(subject uuid, target_store bigint, target_coupon bigint, campaign_title text, starts timestamp with time zone, ends timestamp with time zone, opt_in boolean, budget_cap bigint, budget_curr text) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.update_store_campaign(subject uuid, target_store bigint, target bigint, expected bigint, is_enabled boolean, opt_in boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE c promotions.campaigns;
BEGIN
    IF NOT promotions.owns_store(subject, target_store) THEN RETURN NULL; END IF;
    SELECT * INTO c FROM promotions.campaigns WHERE id = target AND store_id = target_store FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF expected IS NULL OR c.revision <> expected THEN
        RAISE EXCEPTION 'campaign revision conflict' USING ERRCODE = '40001';
    END IF;
    IF is_enabled IS NULL OR opt_in IS NULL THEN
        RAISE EXCEPTION 'invalid state' USING ERRCODE = '22023';
    END IF;
    IF is_enabled AND c.budget_cap_minor IS NOT NULL AND c.spent_minor >= c.budget_cap_minor THEN
        RAISE EXCEPTION 'campaign budget exhausted' USING ERRCODE = '40001';
    END IF;
    UPDATE promotions.campaigns
    SET enabled = is_enabled,
        platform_opt_in = opt_in,
        featured = featured AND opt_in,
        budget_exhausted_at = CASE WHEN is_enabled THEN NULL ELSE budget_exhausted_at END,
        revision = revision + 1
    WHERE id = target
    RETURNING * INTO c;
    RETURN promotions.campaign_json(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.update_store_campaign(subject uuid, target_store bigint, target bigint, expected bigint, is_enabled boolean, opt_in boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.update_store_campaign(subject uuid, target_store bigint, target bigint, expected bigint, is_enabled boolean, opt_in boolean) TO scope_runtime;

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
    SELECT * INTO camp FROM promotions.campaigns
    WHERE store_id = target_store AND coupon_id = c.id
    ORDER BY id DESC
    LIMIT 1
    FOR UPDATE;
    IF FOUND THEN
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
CREATE OR REPLACE FUNCTION promotions.release_order_coupon(target_order bigint) RETURNS boolean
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
    IF redemption.campaign_id IS NOT NULL THEN
        UPDATE promotions.campaigns
        SET spent_minor = greatest(0, spent_minor - redemption.discount_minor),
            revision = revision + 1
        WHERE id = redemption.campaign_id AND budget_cap_minor IS NOT NULL;
    END IF;
    RETURN true;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.release_order_coupon(target_order bigint) FROM PUBLIC;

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
        IF FOUND AND camp.budget_cap_minor IS NOT NULL THEN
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
