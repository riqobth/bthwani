-- +goose Up
ALTER TABLE promotions.coupons ADD COLUMN first_order_only boolean NOT NULL DEFAULT false;
ALTER TABLE promotions.order_redemptions ADD COLUMN first_order_scope text
 CHECK(first_order_scope IS NULL OR first_order_scope IN ('store','platform'));
CREATE INDEX order_redemptions_first_order_scope_idx ON promotions.order_redemptions(store_id,order_id)
 WHERE first_order_scope IS NOT NULL AND released_at IS NULL;

-- +goose StatementBegin
CREATE FUNCTION promotions.first_order_eligible(person bigint, target_store bigint, sponsor text, excluded_order bigint DEFAULT NULL) RETURNS boolean
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT person IS NOT NULL AND sponsor IN ('store','platform')
 AND NOT EXISTS(SELECT FROM commerce.orders o WHERE o.customer_person_id=person AND o.status='completed'
  AND (sponsor='platform' OR o.store_id=target_store) AND o.id IS DISTINCT FROM excluded_order)
 AND NOT EXISTS(SELECT FROM promotions.order_redemptions r JOIN commerce.orders o ON o.id=r.order_id
  WHERE o.customer_person_id=person AND r.first_order_scope IS NOT NULL AND r.released_at IS NULL
   AND (sponsor='platform' OR r.store_id=target_store) AND o.id IS DISTINCT FROM excluded_order);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.first_order_eligible(person bigint, target_store bigint, sponsor text, excluded_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.capture_first_order_scope() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE restricted boolean; person bigint; funding text;
BEGIN
 SELECT k.first_order_only,k.funding_source INTO restricted,funding FROM promotions.coupons k WHERE k.id=NEW.coupon_id;
 IF NOT restricted THEN NEW.first_order_scope:=NULL; RETURN NEW; END IF;
 SELECT o.customer_person_id INTO person FROM commerce.orders o WHERE o.id=NEW.order_id;
 PERFORM 1 FROM identity.people WHERE id=person FOR UPDATE;
 IF funding IS DISTINCT FROM 'merchant' OR NOT promotions.first_order_eligible(person,NEW.store_id,'store',NEW.order_id) THEN
  RAISE EXCEPTION 'First order offer unavailable' USING ERRCODE='40001';
 END IF;
 NEW.first_order_scope:='store';
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.capture_first_order_scope() FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.create_store_coupon_with_eligibility(subject uuid,target_store bigint,coupon_code text,coupon_title text,d_type text,d_value bigint,d_currency text,min_sub bigint,max_red integer,is_active boolean,s_at timestamptz,e_at timestamptz,first_order boolean) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb; c promotions.coupons;
BEGIN
 result:=promotions.create_store_coupon(subject,target_store,coupon_code,coupon_title,d_type,d_value,d_currency,
  min_sub,max_red,is_active,s_at,e_at);
 IF result IS NULL THEN RETURN NULL; END IF;
 UPDATE promotions.coupons SET first_order_only=coalesce(first_order,false)
 WHERE id=(result->>'id')::bigint RETURNING * INTO c;
 RETURN promotions.coupon_json(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.create_store_coupon_with_eligibility(subject uuid,target_store bigint,coupon_code text,coupon_title text,d_type text,d_value bigint,d_currency text,min_sub bigint,max_red integer,is_active boolean,s_at timestamptz,e_at timestamptz,first_order boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.create_store_coupon_with_eligibility(subject uuid,target_store bigint,coupon_code text,coupon_title text,d_type text,d_value bigint,d_currency text,min_sub bigint,max_red integer,is_active boolean,s_at timestamptz,e_at timestamptz,first_order boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.coupon_json(c promotions.coupons) RETURNS jsonb
 LANGUAGE sql IMMUTABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',c.id,'storeId',c.store_id,'code',c.code,'title',c.title,
  'discountType',c.discount_type,'discountValue',c.discount_value,'currency',c.currency,
  'minSubtotalMinor',c.min_subtotal_minor,'maxRedemptions',c.max_redemptions,'redeemedCount',c.redeemed_count,
  'fundingSource',c.funding_source,'active',c.active,'startsAt',c.starts_at,'expiresAt',c.expires_at,
  'revision',c.revision,'createdAt',c.created_at,'updatedAt',c.updated_at,'firstOrderOnly',c.first_order_only);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.coupon_json(c promotions.coupons) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.best_customer_public_discount(target_store bigint,subtotal_minor bigint,curr text,at_time timestamptz,person bigint) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 WITH eligibility AS MATERIALIZED (SELECT promotions.first_order_eligible(person,target_store,'store') eligible)
 SELECT jsonb_build_object('campaignId',c.id,'code',k.code,'title',k.title,'fundingSource',k.funding_source,
  'firstOrderOnly',k.first_order_only,'discountMinor',(e.result->>'discountMinor')::bigint,
  'finalSubtotalMinor',(e.result->>'finalSubtotalMinor')::bigint)
 FROM promotions.campaigns c JOIN promotions.coupons k ON k.id=c.coupon_id AND k.store_id=c.store_id
 CROSS JOIN eligibility CROSS JOIN LATERAL (SELECT promotions.evaluate_coupon_at(k,subtotal_minor,curr,at_time) result) e
 WHERE c.store_id=target_store AND promotions.campaign_available(c,at_time)
 AND (NOT k.first_order_only OR eligibility.eligible)
 AND e.result->>'valid'='true' AND (e.result->>'discountMinor')::bigint>0
 AND (c.budget_cap_minor IS NULL OR (c.budget_currency=curr
  AND (e.result->>'discountMinor')::bigint<=c.budget_cap_minor-c.spent_minor))
 ORDER BY (e.result->>'discountMinor')::bigint DESC,c.id ASC LIMIT 1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.best_customer_public_discount(target_store bigint,subtotal_minor bigint,curr text,at_time timestamptz,person bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.best_public_discount(target_store bigint,subtotal_minor bigint,curr text,at_time timestamptz) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT promotions.best_customer_public_discount(target_store,subtotal_minor,curr,at_time,NULL);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.best_public_discount(target_store bigint,subtotal_minor bigint,curr text,at_time timestamptz) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.customer_discount_quote(subject uuid,target_store bigint,subtotal_minor bigint,curr text) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE person bigint; chosen jsonb;
BEGIN
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject;
 IF NOT FOUND THEN RETURN '401'::jsonb; END IF;
 IF subtotal_minor IS NULL OR subtotal_minor NOT BETWEEN 0 AND 9007199254740991 OR curr IS NULL OR curr !~ '^[A-Z]{3}$'
 THEN RETURN '400'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=target_store) THEN RETURN '404'::jsonb; END IF;
 chosen:=promotions.best_customer_public_discount(target_store,subtotal_minor,curr,statement_timestamp(),person);
 RETURN jsonb_build_object('discount',chosen,'finalSubtotalMinor',coalesce((chosen->>'finalSubtotalMinor')::bigint,subtotal_minor));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.customer_discount_quote(subject uuid,target_store bigint,subtotal_minor bigint,curr text) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.customer_discount_quote(subject uuid,target_store bigint,subtotal_minor bigint,curr text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.customer_coupon_validation(subject uuid,target_store bigint,code text,subtotal bigint,curr text) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE person bigint; c promotions.coupons;
BEGIN
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject;
 IF NOT FOUND THEN RETURN '401'::jsonb; END IF;
 SELECT * INTO c FROM promotions.coupons WHERE store_id=target_store AND coupons.code=upper(btrim(coalesce(customer_coupon_validation.code,'')));
 IF FOUND AND c.first_order_only AND NOT promotions.first_order_eligible(person,target_store,'store') THEN
  RETURN jsonb_build_object('valid',false,'reason','not_found','discountMinor',0,'finalSubtotalMinor',coalesce(subtotal,0));
 END IF;
 IF c.id IS NULL OR NOT c.first_order_only THEN RETURN promotions.validate_store_coupon(target_store,code,subtotal,curr); END IF;
 IF subtotal IS NULL OR subtotal<0 OR curr IS NULL OR curr !~ '^[A-Z]{3}$'
  OR NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=target_store)
  OR EXISTS(SELECT FROM promotions.campaigns WHERE store_id=target_store AND coupon_id=c.id)
 THEN RETURN jsonb_build_object('valid',false,'reason','not_found','discountMinor',0,'finalSubtotalMinor',coalesce(subtotal,0)); END IF;
 RETURN promotions.evaluate_coupon_at(c,subtotal,curr,statement_timestamp())||jsonb_build_object('firstOrderOnly',true);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.customer_coupon_validation(subject uuid,target_store bigint,code text,subtotal bigint,curr text) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.customer_coupon_validation(subject uuid,target_store bigint,code text,subtotal bigint,curr text) TO scope_runtime;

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
 IF c.first_order_only THEN
  RETURN jsonb_build_object('valid',false,'reason','not_found','discountMinor',0,'finalSubtotalMinor',subtotal_minor); END IF;
 IF EXISTS(SELECT FROM promotions.campaigns WHERE store_id=target_store AND coupon_id=c.id) THEN
  RETURN jsonb_build_object('valid',false,'reason','public_automatic','discountMinor',0,'finalSubtotalMinor',subtotal_minor); END IF;
 RETURN promotions.evaluate_coupon_at(c,subtotal_minor,order_currency,statement_timestamp());
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.validate_store_coupon(target_store bigint, coupon_code text, subtotal_minor bigint, order_currency text) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.validate_store_coupon(target_store bigint, coupon_code text, subtotal_minor bigint, order_currency text) TO scope_runtime;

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
          WHERE (m.id = c.store_id)))) AS marketplace, k.first_order_only
   FROM ((promotions.campaigns c
     JOIN merchants.published_stores s ON ((s.id = c.store_id)))
     JOIN promotions.coupons k ON (((k.id = c.coupon_id) AND (k.store_id = c.store_id))))
  WHERE promotions.campaign_available(c,statement_timestamp());


-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.public_campaign_json(c promotions.public_campaigns) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',c.id,'storeId',c.store_id,'storeName',c.store_name,'title',c.title,
  'code',c.code,'discountType',c.discount_type,'discountValue',c.discount_value,'currency',c.currency,
  'firstOrderOnly',c.first_order_only,'minSubtotalMinor',c.min_subtotal_minor,'startsAt',c.starts_at,'endsAt',c.ends_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.public_campaign_json(c promotions.public_campaigns) FROM PUBLIC;
