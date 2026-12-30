-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION promotions.guard_platform_campaign_terms() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF EXISTS(SELECT FROM promotions.coupons WHERE id=OLD.coupon_id AND funding_source='platform')
 AND NEW.featured AND NOT OLD.featured AND NOT finance.platform_offer_available(OLD.coupon_id,NULL) THEN
  RAISE EXCEPTION 'Platform offer requires activation' USING ERRCODE='23514';
 END IF;
 IF EXISTS(SELECT FROM promotions.coupons WHERE id=OLD.coupon_id AND funding_source='platform')
 AND NOT (NEW.spent_minor>OLD.spent_minor AND NEW.spent_minor=NEW.budget_cap_minor
          AND OLD.enabled AND NOT NEW.enabled AND NEW.budget_exhausted_at IS NOT NULL
          AND (to_jsonb(NEW)-ARRAY['spent_minor','revision','updated_at','enabled','budget_exhausted_at']) IS NOT DISTINCT FROM
              (to_jsonb(OLD)-ARRAY['spent_minor','revision','updated_at','enabled','budget_exhausted_at']))
 AND (to_jsonb(NEW)-ARRAY['spent_minor','revision','updated_at','featured']) IS DISTINCT FROM
     (to_jsonb(OLD)-ARRAY['spent_minor','revision','updated_at','featured']) THEN
  RAISE EXCEPTION 'Platform campaign terms are immutable' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.guard_platform_campaign_terms() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.quantity_checkout_quote(subject uuid,target_store bigint,subtotal bigint,curr text,requested jsonb,allow_platform boolean) RETURNS jsonb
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
 chosen:=promotions.best_quantity_public_discount_for_handover(target_store,subtotal,curr,statement_timestamp(),person,lines,allow_platform);
 RETURN jsonb_build_object('discount',chosen,'finalSubtotalMinor',coalesce((chosen->>'finalSubtotalMinor')::bigint,subtotal));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.quantity_checkout_quote(subject uuid,target_store bigint,subtotal bigint,curr text,requested jsonb,allow_platform boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.quantity_checkout_quote(subject uuid,target_store bigint,subtotal bigint,curr text,requested jsonb,allow_platform boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.public_campaign_json(c promotions.public_campaigns) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',c.id,'storeId',c.store_id,'storeName',c.store_name,'title',c.title,
  'code',c.code,'discountType',c.discount_type,'discountValue',c.discount_value,'currency',c.currency,
  'firstOrderOnly',c.first_order_only,'minSubtotalMinor',c.min_subtotal_minor,'startsAt',c.starts_at,'endsAt',c.ends_at)
  || CASE WHEN c.discount_type='buy_x_get_y' THEN jsonb_build_object('quantityOffer',
   promotions.quantity_coupon_json((SELECT coupon_id FROM promotions.campaigns WHERE id=c.id))) ELSE '{}'::jsonb END
  || CASE WHEN EXISTS(SELECT FROM promotions.campaigns p JOIN promotions.coupons k ON k.id=p.coupon_id
    WHERE p.id=c.id AND k.funding_source='platform') THEN jsonb_build_object('fundingSource','platform','handoverScope','pickup')
    ELSE '{}'::jsonb END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.public_campaign_json(c promotions.public_campaigns) FROM PUBLIC;
