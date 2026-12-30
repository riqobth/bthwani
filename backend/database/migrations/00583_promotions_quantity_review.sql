-- +goose Up
CREATE TABLE promotions.order_quantity_allocations (
 order_id bigint PRIMARY KEY REFERENCES promotions.order_redemptions(order_id),
 fingerprint text NOT NULL CHECK(fingerprint ~ '^[a-f0-9]{64}$'),
 allocation jsonb NOT NULL CHECK(jsonb_typeof(allocation)='array')
);


-- +goose StatementBegin
CREATE FUNCTION promotions.quantity_fingerprint(c promotions.coupons,allocation jsonb) RETURNS text
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT encode(sha256(convert_to(jsonb_build_array(c.id,c.discount_value,
  promotions.quantity_coupon_json(c.id),allocation)::text,'UTF8')),'hex');
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.quantity_fingerprint(c promotions.coupons,allocation jsonb) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.quantity_evaluation(c promotions.coupons,subtotal bigint,curr text,at_time timestamptz,lines jsonb) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE base promotions.coupons:=c; result jsonb; allocation jsonb; amount bigint;
BEGIN
 IF c.discount_type<>'buy_x_get_y' THEN RETURN promotions.evaluate_coupon_at(c,subtotal,curr,at_time); END IF;
 base.discount_type:='percent_bps';
 result:=promotions.evaluate_coupon_at(base,subtotal,curr,at_time);
 IF result->>'valid'<>'true' THEN RETURN result; END IF;
 allocation:=promotions.quantity_discount(c,lines);
 amount:=(allocation->>'discountMinor')::bigint;
 IF amount IS NULL OR amount<=0 OR amount>subtotal THEN
  RETURN jsonb_build_object('valid',false,'reason','quantity_not_met','discountMinor',0,'finalSubtotalMinor',subtotal);
 END IF;
 RETURN result||jsonb_build_object('discountType',c.discount_type,'discountMinor',amount,
  'finalSubtotalMinor',subtotal-amount,'quantityOffer',promotions.quantity_coupon_json(c.id),
  'quantityAllocations',allocation->'allocations',
  'quantityFingerprint',promotions.quantity_fingerprint(c,allocation->'allocations'));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.quantity_evaluation(c promotions.coupons,subtotal bigint,curr text,at_time timestamptz,lines jsonb) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.priced_quantity_lines(target_store bigint,requested jsonb,subtotal bigint,curr text) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE lines jsonb; gross numeric; n bigint;
BEGIN
 IF jsonb_typeof(requested) IS DISTINCT FROM 'array' OR jsonb_array_length(requested) NOT BETWEEN 1 AND 50 THEN RETURN NULL; END IF;
 IF EXISTS(SELECT FROM jsonb_to_recordset(requested) AS x("itemId" bigint,quantity integer)
  WHERE "itemId" IS NULL OR "itemId"<1 OR quantity IS NULL OR quantity NOT BETWEEN 1 AND 10000)
 OR (SELECT count(DISTINCT x."itemId") FROM jsonb_to_recordset(requested) AS x("itemId" bigint))<>jsonb_array_length(requested)
 THEN RETURN NULL; END IF;
 SELECT count(*),sum(i.price_minor::numeric*x.quantity),
  jsonb_agg(jsonb_build_object('itemId',i.id,'quantity',x.quantity,'unitPriceMinor',i.price_minor,
   'identityVersion',catalog.offer_snapshot_identity(i.id)) ORDER BY i.id)
 INTO n,gross,lines FROM jsonb_to_recordset(requested) AS x("itemId" bigint,quantity integer)
 JOIN catalog.public_store_items v ON v.id=x."itemId" AND v.store_id=target_store AND v.currency=curr
 JOIN catalog.store_items i ON i.id=v.id;
 IF n<>jsonb_array_length(requested) OR gross IS DISTINCT FROM subtotal::numeric THEN RETURN NULL; END IF;
 RETURN lines;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.priced_quantity_lines(target_store bigint,requested jsonb,subtotal bigint,curr text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.best_quantity_public_discount(target_store bigint,subtotal bigint,curr text,at_time timestamptz,person bigint,lines jsonb) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 WITH eligibility AS MATERIALIZED (SELECT promotions.first_order_eligible(person,target_store,'store') eligible)
 SELECT jsonb_build_object('campaignId',c.id,'code',k.code,'title',k.title,'fundingSource',k.funding_source,
  'firstOrderOnly',k.first_order_only,'discountMinor',(e.result->>'discountMinor')::bigint,
  'finalSubtotalMinor',(e.result->>'finalSubtotalMinor')::bigint)
  || coalesce((SELECT jsonb_object_agg(key,value) FROM jsonb_each(e.result)
     WHERE key IN ('quantityOffer','quantityAllocations','quantityFingerprint')),'{}'::jsonb)
 FROM promotions.campaigns c JOIN promotions.coupons k ON k.id=c.coupon_id AND k.store_id=c.store_id
 CROSS JOIN eligibility CROSS JOIN LATERAL (SELECT promotions.quantity_evaluation(k,subtotal,curr,at_time,lines) result) e
 WHERE c.store_id=target_store AND k.bound_person_id IS NULL AND promotions.campaign_available(c,at_time)
 AND (NOT k.first_order_only OR eligibility.eligible)
 AND e.result->>'valid'='true' AND (e.result->>'discountMinor')::bigint>0
 AND (c.budget_cap_minor IS NULL OR (c.budget_currency=curr AND (e.result->>'discountMinor')::bigint<=c.budget_cap_minor-c.spent_minor))
 ORDER BY (e.result->>'discountMinor')::bigint DESC,c.id ASC LIMIT 1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.best_quantity_public_discount(target_store bigint,subtotal bigint,curr text,at_time timestamptz,person bigint,lines jsonb) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.quantity_public_quote(subject uuid,target_store bigint,subtotal bigint,curr text,requested jsonb) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE person bigint; lines jsonb; chosen jsonb;
BEGIN
 IF subtotal IS NULL OR subtotal NOT BETWEEN 0 AND 9007199254740991 OR curr IS NULL OR curr !~ '^[A-Z]{3}$' THEN RETURN '400'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=target_store) THEN RETURN '404'::jsonb; END IF;
 IF subject IS NOT NULL THEN
  SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject;
  IF NOT FOUND THEN RETURN '401'::jsonb; END IF;
 END IF;
 lines:=promotions.priced_quantity_lines(target_store,requested,subtotal,curr);
 IF lines IS NULL THEN RETURN '409'::jsonb; END IF;
 chosen:=promotions.best_quantity_public_discount(target_store,subtotal,curr,statement_timestamp(),person,lines);
 RETURN jsonb_build_object('discount',chosen,'finalSubtotalMinor',coalesce((chosen->>'finalSubtotalMinor')::bigint,subtotal));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.quantity_public_quote(subject uuid,target_store bigint,subtotal bigint,curr text,requested jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.quantity_public_quote(subject uuid,target_store bigint,subtotal bigint,curr text,requested jsonb) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.quantity_private_quote(subject uuid,target_store bigint,code text,subtotal bigint,curr text,requested jsonb) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE person bigint; lines jsonb; c promotions.coupons; base jsonb;
BEGIN
 IF subject IS NOT NULL THEN
  SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject;
  IF NOT FOUND THEN RETURN '401'::jsonb; END IF;
 END IF;
 lines:=promotions.priced_quantity_lines(target_store,requested,subtotal,curr);
 IF lines IS NULL THEN RETURN '409'::jsonb; END IF;
 SELECT * INTO c FROM promotions.coupons WHERE store_id=target_store AND coupons.code=upper(btrim(quantity_private_quote.code));
 IF NOT FOUND OR (c.bound_person_id IS NOT NULL AND c.bound_person_id IS DISTINCT FROM person)
  OR (c.first_order_only AND NOT promotions.first_order_eligible(person,target_store,'store'))
  OR NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=target_store)
  OR EXISTS(SELECT FROM promotions.campaigns WHERE store_id=target_store AND coupon_id=c.id)
 THEN RETURN jsonb_build_object('valid',false,'reason','not_found','discountMinor',0,'finalSubtotalMinor',subtotal); END IF;
 RETURN promotions.quantity_evaluation(c,subtotal,curr,statement_timestamp(),lines)
  ||jsonb_build_object('firstOrderOnly',c.first_order_only,'customerBound',c.bound_person_id IS NOT NULL);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.quantity_private_quote(subject uuid,target_store bigint,code text,subtotal bigint,curr text,requested jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.quantity_private_quote(subject uuid,target_store bigint,code text,subtotal bigint,curr text,requested jsonb) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.order_quantity_lines(target_order bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE lines jsonb; n bigint; matched bigint;
BEGIN
 IF EXISTS(SELECT FROM commerce.order_measured_quantities WHERE order_id=target_order) THEN RETURN NULL; END IF;
 PERFORM 1 FROM catalog.store_items i JOIN commerce.order_items o ON o.item_id=i.id
  WHERE o.order_id=target_order ORDER BY i.id FOR SHARE OF i;
 SELECT count(*),count(i.id) FILTER(WHERE i.price_minor=o.unit_price_minor AND i.stock_id=o.catalog_stock_id),
  jsonb_agg(jsonb_build_object('itemId',o.item_id,'quantity',o.quantity,'unitPriceMinor',o.unit_price_minor,
   'identityVersion',catalog.offer_snapshot_identity(i.id)) ORDER BY o.item_id)
 INTO n,matched,lines FROM commerce.order_items o LEFT JOIN catalog.store_items i ON i.id=o.item_id WHERE o.order_id=target_order;
 IF n NOT BETWEEN 1 AND 50 OR n<>matched THEN RETURN NULL; END IF;
 RETURN lines;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.order_quantity_lines(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.order_item_removal_economics(target_order bigint, remaining_subtotal bigint) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE r promotions.order_redemptions%ROWTYPE; o commerce.orders%ROWTYPE; gross numeric; expected_discount bigint;
BEGIN
 SELECT * INTO o FROM commerce.orders WHERE id=target_order;
 IF NOT FOUND OR remaining_subtotal IS NULL OR remaining_subtotal<0 THEN RETURN NULL; END IF;
 SELECT coalesce(sum(line_total_minor::numeric),0) INTO gross FROM commerce.order_items WHERE order_id=target_order;
 IF gross>9007199254740991 OR remaining_subtotal>gross THEN RETURN NULL; END IF;
 SELECT * INTO r FROM promotions.order_redemptions WHERE order_id=target_order;
 IF NOT FOUND THEN
  IF gross<>o.total_minor THEN RETURN NULL; END IF;
  RETURN jsonb_build_object('discountMinor',0,'couponId',NULL,'fundingSource',NULL);
 END IF;
 IF r.discount_type='buy_x_get_y' THEN
  IF r.released_at IS NOT NULL OR r.store_id<>o.store_id OR r.currency<>o.currency
   OR r.subtotal_minor<>gross OR r.final_total_minor<>o.total_minor OR remaining_subtotal<>gross
   OR NOT EXISTS(SELECT FROM promotions.order_quantity_allocations a WHERE a.order_id=target_order
      AND (SELECT coalesce(sum((v->>'discountMinor')::numeric),0) FROM jsonb_array_elements(a.allocation) v)=r.discount_minor)
  THEN RETURN NULL; END IF;
  RETURN jsonb_build_object('discountMinor',r.discount_minor,'couponId',r.coupon_id,'fundingSource',r.funding_source,
   'originalDiscountMinor',r.discount_minor,'campaignId',r.campaign_id);
 END IF;
 expected_discount:=CASE WHEN r.discount_type='fixed_minor' THEN least(r.discount_value,r.subtotal_minor)
   WHEN r.discount_type='percent_bps' AND r.discount_value BETWEEN 1 AND 10000
   THEN least(promotions.percent_discount_minor(r.subtotal_minor,r.discount_value),r.subtotal_minor) END;
 IF r.released_at IS NOT NULL OR r.store_id<>o.store_id OR r.currency<>o.currency
   OR r.funding_source<>'merchant' OR r.subtotal_minor<>gross
   OR r.final_total_minor<>o.total_minor OR r.discount_minor IS DISTINCT FROM expected_discount
   OR NOT EXISTS(SELECT FROM promotions.coupons c WHERE c.id=r.coupon_id AND c.store_id=r.store_id AND c.code=r.code)
 THEN RETURN NULL; END IF;
 -- Reprice the unfulfilled lines using the captured coupon terms. The
 -- payer reviews this exact total before any adjustment is applied.
 expected_discount:=CASE WHEN r.discount_type='fixed_minor' THEN least(r.discount_value,remaining_subtotal)
   WHEN r.discount_type='percent_bps' THEN least(promotions.percent_discount_minor(remaining_subtotal,r.discount_value),remaining_subtotal) END;
 IF expected_discount IS NULL OR expected_discount>r.discount_minor THEN RETURN NULL; END IF;
 RETURN jsonb_build_object('discountMinor',expected_discount,
   'couponId',r.coupon_id,'fundingSource',r.funding_source,'originalDiscountMinor',r.discount_minor,
   'campaignId',r.campaign_id);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.order_item_removal_economics(target_order bigint, remaining_subtotal bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.evaluate_coupon_at(c promotions.coupons, subtotal_minor bigint, order_currency text, at_time timestamptz) RETURNS jsonb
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
    IF c.discount_type='buy_x_get_y' THEN
        RETURN jsonb_build_object('valid',false,'reason','item_context_required','discountMinor',0,'finalSubtotalMinor',subtotal_minor);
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
    evaluated jsonb; lines jsonb; allocation jsonb;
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
    IF c.discount_type='buy_x_get_y' THEN
        lines:=promotions.order_quantity_lines(target_order);
        evaluated:=promotions.quantity_evaluation(c,ord.total_minor,ord.currency,now_ts,lines);
        IF evaluated->>'valid' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Quantity offer unavailable' USING ERRCODE='40001'; END IF;
        discount:=(evaluated->>'discountMinor')::bigint;
        allocation:=evaluated->'quantityAllocations';
    ELSIF c.discount_type = 'fixed_minor' THEN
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
    IF c.discount_type='buy_x_get_y' THEN
        INSERT INTO promotions.order_quantity_allocations(order_id,fingerprint,allocation)
        VALUES(ord.id,evaluated->>'quantityFingerprint',allocation);
    END IF;
    RETURN discount;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.redeem_order_coupon(target_store bigint, coupon_code text, target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.public_campaign_json(c promotions.public_campaigns) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',c.id,'storeId',c.store_id,'storeName',c.store_name,'title',c.title,
  'code',c.code,'discountType',c.discount_type,'discountValue',c.discount_value,'currency',c.currency,
  'firstOrderOnly',c.first_order_only,'minSubtotalMinor',c.min_subtotal_minor,'startsAt',c.starts_at,'endsAt',c.ends_at)
  || CASE WHEN c.discount_type='buy_x_get_y' THEN jsonb_build_object('quantityOffer',
   promotions.quantity_coupon_json((SELECT coupon_id FROM promotions.campaigns WHERE id=c.id))) ELSE '{}'::jsonb END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.public_campaign_json(c promotions.public_campaigns) FROM PUBLIC;
