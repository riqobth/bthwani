-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION promotions.campaign_json(c promotions.campaigns) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object('id',c.id,'storeId',c.store_id,'couponId',c.coupon_id,
        'title',c.title,'startsAt',c.starts_at,'endsAt',c.ends_at,'enabled',c.enabled,
        'platformOptIn',c.platform_opt_in,'featured',c.featured,'revision',c.revision);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.campaign_json(c promotions.campaigns) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.campaign_results(subject uuid, target_store bigint, days integer) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT CASE WHEN target_store IS NOT NULL AND promotions.owns_store(subject,target_store) THEN (
  SELECT jsonb_set(report,'{rows}',coalesce((
   SELECT jsonb_agg(value||'{"platformRevenueMinor":null}'::jsonb ORDER BY ordinal)
   FROM jsonb_array_elements(report->'rows') WITH ORDINALITY AS row(value,ordinal)
  ),'[]'::jsonb)) FROM (SELECT promotions.campaign_results_data(target_store,days) report) data
 ) ELSE NULL END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.campaign_results(subject uuid, target_store bigint, days integer) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.campaign_results(subject uuid, target_store bigint, days integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.campaign_results_data(target_store bigint, days integer) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE until_ts timestamptz:=statement_timestamp(); from_ts timestamptz; result jsonb;
BEGIN
 IF days IS NULL OR days NOT IN (7,30) THEN RAISE EXCEPTION 'invalid period' USING ERRCODE='22023'; END IF;
 from_ts:=until_ts-make_interval(hours=>days*24);
 WITH cohort AS (
  SELECT c.id campaign_id,o.id order_id,true coupon,false linked,d.discount_minor
  FROM promotions.campaigns c JOIN promotions.order_redemptions d ON d.coupon_id=c.coupon_id
  JOIN commerce.orders o ON o.id=d.order_id AND o.store_id=c.store_id
  WHERE (target_store IS NULL OR c.store_id=target_store) AND o.status='completed'
   AND d.released_at IS NULL AND o.created_at>=from_ts AND o.created_at<until_ts
  UNION ALL
  SELECT c.id,o.id,false,true,0::bigint
  FROM commerce.checkout_attempts a JOIN commerce.orders o
    ON o.request_id=a.request_id AND o.customer_person_id=a.customer_person_id
  JOIN promotions.campaigns c ON c.store_id=o.store_id AND c.id=CASE
   WHEN jsonb_typeof(a.reviewed_body->'campaignId')='number'
    AND a.reviewed_body->>'campaignId' ~ '^[1-9][0-9]{0,15}$'
   THEN (a.reviewed_body->>'campaignId')::bigint END
  WHERE (target_store IS NULL OR c.store_id=target_store) AND o.status='completed'
   AND a.reviewed_body->>'storeId'=o.store_id::text
   AND o.created_at>=from_ts AND o.created_at<until_ts
 ), orders AS (
  SELECT campaign_id,order_id,bool_or(coupon) coupon,bool_or(linked) linked,sum(discount_minor) discount
  FROM cohort GROUP BY campaign_id,order_id
 ), evidence AS (
  SELECT x.*,o.currency,o.total_minor,o.customer_person_id,
   s.id settlement_id,coalesce(f.refunded,0) refunded,coalesce(r.revenue,0)+coalesce(fr.revenue,0) revenue,
   EXISTS(SELECT FROM commerce.orders earlier WHERE earlier.customer_person_id=o.customer_person_id
    AND earlier.store_id=o.store_id AND earlier.status='completed'
    AND (earlier.created_at,earlier.id)<(o.created_at,o.id)) is_returning
  FROM orders x JOIN commerce.orders o ON o.id=x.order_id
  LEFT JOIN finance.journal_entries s ON s.idempotency_key='order_settle:'||o.id::text
   AND s.reference_type='order_settle' AND s.reference_id=o.id AND s.currency=o.currency AND s.amount_minor=o.total_minor
  LEFT JOIN LATERAL (
   SELECT sum(j.amount_minor) refunded FROM finance.journal_entries j
   WHERE j.reference_type='order_refund' AND j.reference_id=o.id AND j.currency=o.currency
  ) f ON s.id IS NOT NULL
  LEFT JOIN LATERAL (
   SELECT sum(p.amount_minor) revenue FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
   WHERE p.entry_id=s.id AND a.owner_type='platform' AND a.owner_id=0 AND a.account_kind='revenue'
    AND a.currency=o.currency
  ) r ON true
  LEFT JOIN LATERAL (
   SELECT sum(p.amount_minor) revenue FROM finance.journal_entries j JOIN finance.postings p ON p.entry_id=j.id
   JOIN finance.accounts a ON a.id=p.account_id
   WHERE s.id IS NOT NULL AND j.reference_type='order_refund' AND j.reference_id=o.id AND j.currency=o.currency
    AND a.owner_type='platform' AND a.owner_id=0 AND a.account_kind='revenue' AND a.currency=o.currency
  ) fr ON true
 ), totals AS (
  SELECT campaign_id,currency,count(*) FILTER(WHERE coupon) completed,
   coalesce(sum(total_minor) FILTER(WHERE coupon),0) sales,coalesce(sum(discount) FILTER(WHERE coupon),0) discount,
   count(settlement_id) FILTER(WHERE coupon) settled,coalesce(sum(total_minor) FILTER(WHERE coupon AND settlement_id IS NOT NULL),0) settled_minor,
   count(*) FILTER(WHERE coupon AND refunded>0) refunded_orders,coalesce(sum(refunded) FILTER(WHERE coupon),0) refund_minor,
   count(*) FILTER(WHERE linked) linked_orders,
   count(DISTINCT customer_person_id) FILTER(WHERE coupon AND is_returning) returning_customers,
   coalesce(sum(revenue) FILTER(WHERE coupon),0) platform_revenue
  FROM evidence GROUP BY campaign_id,currency
 )
 SELECT jsonb_build_object('from',from_ts,'until',until_ts,'days',days,'rows',coalesce(jsonb_agg(
  jsonb_build_object('campaignId',campaign_id,'currency',currency,'completedOrders',completed,
   'salesMinor',sales,'discountMinor',discount,'settledOrders',settled,'settledMinor',settled_minor,
   'refundedOrders',refunded_orders,'refundMinor',refund_minor,'linkedOrders',linked_orders,
   'returningCustomers',returning_customers,'platformRevenueMinor',platform_revenue)
   ORDER BY campaign_id,currency),'[]'::jsonb)) INTO result FROM totals;
 RETURN result;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.campaign_results_data(target_store bigint, days integer) FROM PUBLIC;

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
CREATE FUNCTION promotions.create_campaign(subject uuid, target_store bigint, target_coupon bigint, campaign_title text, starts timestamp with time zone, ends timestamp with time zone, opt_in boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE c promotions.campaigns; k promotions.coupons;
BEGIN
    IF NOT promotions.owns_store(subject,target_store) THEN RETURN NULL; END IF;
    IF campaign_title IS NULL OR char_length(btrim(campaign_title)) NOT BETWEEN 1 AND 80
       OR btrim(campaign_title) ~ '[[:cntrl:]]' OR starts IS NULL OR ends IS NULL OR ends<=starts THEN
        RAISE EXCEPTION 'invalid campaign' USING ERRCODE='22023';
    END IF;
    SELECT * INTO k FROM promotions.coupons WHERE id=target_coupon AND store_id=target_store FOR SHARE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF NOT k.active OR k.redeemed_count>=k.max_redemptions
       OR greatest(starts,k.starts_at,clock_timestamp())>=least(ends,k.expires_at) THEN
        RAISE EXCEPTION 'no usable coupon window' USING ERRCODE='22023';
    END IF;
    INSERT INTO promotions.campaigns(store_id,coupon_id,title,starts_at,ends_at,platform_opt_in)
    VALUES(target_store,target_coupon,btrim(campaign_title),starts,ends,coalesce(opt_in,false))
    RETURNING * INTO c;
    RETURN promotions.campaign_json(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.create_campaign(subject uuid, target_store bigint, target_coupon bigint, campaign_title text, starts timestamp with time zone, ends timestamp with time zone, opt_in boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.create_campaign(subject uuid, target_store bigint, target_coupon bigint, campaign_title text, starts timestamp with time zone, ends timestamp with time zone, opt_in boolean) TO scope_runtime;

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
CREATE FUNCTION promotions.feature_campaign(subject uuid, target bigint, expected bigint, is_featured boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE c promotions.campaigns;
BEGIN
    PERFORM 1 FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
    WHERE l.provider_subject=subject AND o.state='active' FOR SHARE OF l,o;
    IF NOT FOUND THEN RETURN NULL; END IF;
    SELECT * INTO c FROM promotions.campaigns WHERE id=target FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF expected IS NULL OR c.revision<>expected OR (is_featured AND NOT c.platform_opt_in) THEN
        RAISE EXCEPTION 'campaign conflict or consent missing' USING ERRCODE='40001';
    END IF;
    IF is_featured IS NULL THEN RAISE EXCEPTION 'invalid state' USING ERRCODE='22023'; END IF;
    UPDATE promotions.campaigns SET featured=is_featured,revision=revision+1 WHERE id=target RETURNING * INTO c;
    RETURN promotions.campaign_json(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.feature_campaign(subject uuid, target bigint, expected bigint, is_featured boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.feature_campaign(subject uuid, target bigint, expected bigint, is_featured boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.featured_campaigns() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',x.id,'storeId',x.store_id,'storeName',x.store_name,
  'title',x.title,'code',x.code,'endsAt',x.ends_at) ORDER BY x.id DESC),'[]'::jsonb)
 FROM (SELECT * FROM promotions.public_campaigns WHERE marketplace ORDER BY id DESC LIMIT 12) x;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.featured_campaigns() FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.featured_campaigns() TO scope_runtime;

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
CREATE FUNCTION promotions.operator_campaign_results(subject uuid, days integer) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT CASE WHEN EXISTS (
        SELECT 1 FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
        WHERE l.provider_subject=subject AND o.state='active'
    ) THEN promotions.campaign_results_data(NULL,days) ELSE NULL END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.operator_campaign_results(subject uuid, days integer) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.operator_campaign_results(subject uuid, days integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.operator_campaigns() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(promotions.campaign_json(c)||jsonb_build_object('storeName',s.name,
        'eligibleNow',c.platform_opt_in AND EXISTS (
            SELECT FROM promotions.public_campaigns p JOIN merchants.published_stores m ON m.id=p.store_id
            WHERE p.id=c.id))
        ORDER BY c.id DESC),'[]'::jsonb)
    FROM promotions.campaigns c JOIN merchants.stores s ON s.id=c.store_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.operator_campaigns() FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.operator_campaigns() TO scope_runtime;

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
 IF NOT EXISTS(SELECT FROM merchants.direct_stores WHERE id=target_store) THEN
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
CREATE FUNCTION promotions.public_campaign_detail(target_store bigint, target_campaign bigint, market boolean) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT promotions.public_campaign_json(c) FROM promotions.public_campaigns c
 WHERE c.store_id=target_store AND c.id=target_campaign AND (NOT market OR c.marketplace);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.public_campaign_detail(target_store bigint, target_campaign bigint, market boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.public_campaign_detail(target_store bigint, target_campaign bigint, market boolean) TO scope_runtime;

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
REVOKE ALL ON FUNCTION promotions.public_campaign_json(c promotions.public_campaigns) FROM PUBLIC;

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
REVOKE ALL ON FUNCTION promotions.public_campaign_page(before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.public_campaign_page(before_id bigint) TO scope_runtime;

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
REVOKE ALL ON FUNCTION promotions.public_store_campaigns(target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.public_store_campaigns(target_store bigint) TO scope_runtime;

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
REVOKE ALL ON FUNCTION promotions.store_campaigns(subject uuid, target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.store_campaigns(subject uuid, target_store bigint) TO scope_runtime;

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
REVOKE ALL ON FUNCTION promotions.update_store_campaign(subject uuid, target_store bigint, target bigint, expected bigint, is_enabled boolean, opt_in boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.update_store_campaign(subject uuid, target_store bigint, target bigint, expected bigint, is_enabled boolean, opt_in boolean) TO scope_runtime;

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
REVOKE ALL ON FUNCTION promotions.validate_store_coupon(target_store bigint, coupon_code text, subtotal_minor bigint, order_currency text) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.validate_store_coupon(target_store bigint, coupon_code text, subtotal_minor bigint, order_currency text) TO scope_runtime;
