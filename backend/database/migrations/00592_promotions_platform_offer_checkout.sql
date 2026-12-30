-- +goose Up
ALTER TABLE promotions.coupons DROP CONSTRAINT coupons_funding_source_check,
 ADD CONSTRAINT coupons_funding_source_check CHECK(funding_source IN ('merchant','platform')),
 ADD CONSTRAINT platform_coupon_first_order CHECK(funding_source='merchant' OR
  (first_order_only AND discount_type IN ('fixed_minor','percent_bps')));
ALTER TABLE promotions.order_redemptions DROP CONSTRAINT order_redemptions_funding_source_check,
 ADD CONSTRAINT order_redemptions_funding_source_check CHECK(funding_source IN ('merchant','platform'));

-- +goose StatementBegin
CREATE FUNCTION promotions.create_platform_offer(target_store bigint,offer_code text,offer_title text,kind text,value bigint,curr text,minimum bigint,cap bigint,starts timestamptz,ends timestamptz) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE coupon bigint; campaign bigint;
BEGIN
 INSERT INTO promotions.coupons(store_id,code,title,discount_type,discount_value,currency,min_subtotal_minor,
  funding_source,active,starts_at,expires_at,first_order_only)
 VALUES(target_store,offer_code,offer_title,kind,value,CASE WHEN kind='fixed_minor' THEN curr END,minimum,
  'platform',true,starts,ends,true) RETURNING id INTO coupon;
 INSERT INTO promotions.campaigns(store_id,coupon_id,title,starts_at,ends_at,enabled,platform_opt_in,budget_cap_minor,budget_currency)
 VALUES(target_store,coupon,offer_title,starts,ends,true,true,cap,curr) RETURNING id INTO campaign;
 RETURN jsonb_build_object('couponId',coupon,'campaignId',campaign);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.create_platform_offer(target_store bigint,offer_code text,offer_title text,kind text,value bigint,curr text,minimum bigint,cap bigint,starts timestamptz,ends timestamptz) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.campaign_available(c promotions.campaigns,at_time timestamptz) RETURNS boolean
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT c.enabled AND c.starts_at<=at_time AND c.ends_at>at_time
  AND (c.budget_cap_minor IS NULL OR c.spent_minor<c.budget_cap_minor)
  AND EXISTS(SELECT FROM merchants.published_stores m WHERE m.id=c.store_id)
  AND EXISTS(SELECT FROM promotions.coupons k WHERE k.id=c.coupon_id AND k.store_id=c.store_id
   AND (k.funding_source='merchant' OR finance.platform_offer_available(k.id,NULL)) AND k.active AND (k.starts_at IS NULL OR k.starts_at<=at_time)
   AND (k.expires_at IS NULL OR k.expires_at>at_time)
   AND (k.max_redemptions IS NULL OR k.redeemed_count<k.max_redemptions));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.campaign_available(c promotions.campaigns,at_time timestamptz) FROM PUBLIC;
-- +goose StatementBegin
CREATE FUNCTION promotions.best_quantity_public_discount_for_handover(target_store bigint,subtotal bigint,curr text,at_time timestamptz,person bigint,lines jsonb,allow_platform boolean) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$

 SELECT jsonb_build_object('campaignId',c.id,'code',k.code,'title',k.title,'fundingSource',k.funding_source,
  'firstOrderOnly',k.first_order_only,'discountMinor',(e.result->>'discountMinor')::bigint,
  'finalSubtotalMinor',(e.result->>'finalSubtotalMinor')::bigint)
  || coalesce((SELECT jsonb_object_agg(key,value) FROM jsonb_each(e.result)
     WHERE key IN ('quantityOffer','quantityAllocations','quantityFingerprint')),'{}'::jsonb)
 FROM promotions.campaigns c JOIN promotions.coupons k ON k.id=c.coupon_id AND k.store_id=c.store_id
 CROSS JOIN LATERAL (SELECT promotions.quantity_evaluation(k,subtotal,curr,at_time,lines) result) e
 WHERE c.store_id=target_store AND k.bound_person_id IS NULL AND promotions.campaign_available(c,at_time)
 AND (NOT k.first_order_only OR promotions.first_order_eligible(person,target_store,
  CASE WHEN k.funding_source='platform' THEN 'platform' ELSE 'store' END))
 AND (k.funding_source='merchant' OR (allow_platform AND finance.platform_offer_available(k.id,curr) AND (e.result->>'discountMinor')::bigint<subtotal))
 AND e.result->>'valid'='true' AND (e.result->>'discountMinor')::bigint>0
 AND (c.budget_cap_minor IS NULL OR (c.budget_currency=curr AND (e.result->>'discountMinor')::bigint<=c.budget_cap_minor-c.spent_minor))
 ORDER BY (e.result->>'discountMinor')::bigint DESC,c.id ASC LIMIT 1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.best_quantity_public_discount_for_handover(target_store bigint,subtotal bigint,curr text,at_time timestamptz,person bigint,lines jsonb,allow_platform boolean) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.best_quantity_public_discount(target_store bigint,subtotal bigint,curr text,at_time timestamptz,person bigint,lines jsonb) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT promotions.best_quantity_public_discount_for_handover(target_store,subtotal,curr,at_time,person,lines,false);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.best_quantity_public_discount(target_store bigint,subtotal bigint,curr text,at_time timestamptz,person bigint,lines jsonb) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.capture_first_order_scope() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE restricted boolean; person bigint; funding text;
BEGIN
 SELECT k.first_order_only,k.funding_source INTO restricted,funding FROM promotions.coupons k WHERE k.id=NEW.coupon_id;
 IF NOT restricted THEN NEW.first_order_scope:=NULL; RETURN NEW; END IF;
 SELECT o.customer_person_id INTO person FROM commerce.orders o WHERE o.id=NEW.order_id;
 PERFORM 1 FROM identity.people WHERE id=person FOR UPDATE;
 IF funding='platform' AND NOT finance.platform_offer_available(NEW.coupon_id,NEW.currency) THEN
  RAISE EXCEPTION 'Platform offer unavailable' USING ERRCODE='40001'; END IF;
 IF funding NOT IN ('merchant','platform') OR NOT promotions.first_order_eligible(person,NEW.store_id,
  CASE WHEN funding='platform' THEN 'platform' ELSE 'store' END,NEW.order_id) THEN
  RAISE EXCEPTION 'First order offer unavailable' USING ERRCODE='40001';
 END IF;
 NEW.first_order_scope:=CASE WHEN funding='platform' THEN 'platform' ELSE 'store' END;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.capture_first_order_scope() FROM PUBLIC;
-- +goose StatementBegin
CREATE FUNCTION promotions.guard_platform_offer_terms() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF OLD.funding_source='platform' AND
  (to_jsonb(NEW)-ARRAY['redeemed_count','revision','updated_at']) IS DISTINCT FROM
  (to_jsonb(OLD)-ARRAY['redeemed_count','revision','updated_at'])
 THEN RAISE EXCEPTION 'Platform offer terms are immutable' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.guard_platform_offer_terms() FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.order_item_removal_economics(target_order bigint,remaining_subtotal bigint) RETURNS jsonb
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
   OR (r.funding_source<>'merchant' AND NOT
    (r.funding_source='platform' AND remaining_subtotal=gross AND EXISTS(SELECT FROM finance.platform_offer_allocations a
      WHERE a.order_id=target_order AND a.amount_minor=r.discount_minor AND a.currency=r.currency))) OR r.subtotal_minor<>gross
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
REVOKE ALL ON FUNCTION promotions.order_item_removal_economics(target_order bigint,remaining_subtotal bigint) FROM PUBLIC;
