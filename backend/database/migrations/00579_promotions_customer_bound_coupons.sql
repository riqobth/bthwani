-- +goose Up
ALTER TABLE promotions.coupons ADD COLUMN bound_person_id bigint REFERENCES identity.people(id),
 ADD COLUMN creation_request_id uuid, ADD COLUMN creation_fingerprint bytea,
 ADD CONSTRAINT coupons_bound_creation_check CHECK (
  (bound_person_id IS NULL AND creation_request_id IS NULL AND creation_fingerprint IS NULL)
  OR (bound_person_id IS NOT NULL AND creation_request_id IS NOT NULL AND octet_length(creation_fingerprint)=32));
CREATE UNIQUE INDEX coupons_bound_request_idx ON promotions.coupons(store_id,creation_request_id)
 WHERE creation_request_id IS NOT NULL;

CREATE TABLE promotions.customer_coupon_codes (
 person_id bigint NOT NULL REFERENCES identity.people(id),
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 digest bytea NOT NULL UNIQUE CHECK(octet_length(digest)=32),
 issued_at timestamptz NOT NULL, expires_at timestamptz NOT NULL,
 consumed_at timestamptz, revoked_at timestamptz,
 PRIMARY KEY(person_id,store_id), CHECK(expires_at>issued_at)
);
CREATE INDEX customer_coupon_codes_issuance_idx ON promotions.customer_coupon_codes(person_id,issued_at);

-- +goose StatementBegin
CREATE FUNCTION promotions.issue_customer_coupon_code(subject uuid,target_store bigint,code_digest bytea) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE person bigint; at_time timestamptz; previous timestamptz;
BEGIN
 SELECT l.person_id INTO person FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
 WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
 IF NOT FOUND THEN RETURN '401'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=target_store) THEN RETURN '404'::jsonb; END IF;
 IF code_digest IS NULL OR octet_length(code_digest)<>32 THEN RETURN '400'::jsonb; END IF;
 at_time:=clock_timestamp();
 SELECT issued_at INTO previous FROM promotions.customer_coupon_codes WHERE person_id=person AND store_id=target_store;
 IF previous>at_time-interval '30 seconds' OR
  (SELECT count(*) FROM promotions.customer_coupon_codes WHERE person_id=person AND issued_at>at_time-interval '1 hour')>=10
 THEN RETURN '429'::jsonb; END IF;
 INSERT INTO promotions.customer_coupon_codes(person_id,store_id,digest,issued_at,expires_at)
 VALUES(person,target_store,code_digest,at_time,at_time+interval '15 minutes')
 ON CONFLICT(person_id,store_id) DO UPDATE SET digest=excluded.digest,issued_at=excluded.issued_at,
  expires_at=excluded.expires_at,consumed_at=NULL,revoked_at=NULL;
 RETURN jsonb_build_object('expiresAt',at_time+interval '15 minutes');
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.issue_customer_coupon_code(subject uuid,target_store bigint,code_digest bytea) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.issue_customer_coupon_code(subject uuid,target_store bigint,code_digest bytea) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.revoke_customer_coupon_code(subject uuid,target_store bigint) RETURNS boolean
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE person bigint;
BEGIN
 SELECT l.person_id INTO person FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
 WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
 IF NOT FOUND THEN RETURN false; END IF;
 UPDATE promotions.customer_coupon_codes SET revoked_at=coalesce(revoked_at,clock_timestamp())
 WHERE person_id=person AND store_id=target_store AND consumed_at IS NULL;
 RETURN true;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.revoke_customer_coupon_code(subject uuid,target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.revoke_customer_coupon_code(subject uuid,target_store bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.create_bound_store_coupon(subject uuid,target_store bigint,coupon_code text,coupon_title text,d_type text,d_value bigint,d_currency text,min_sub bigint,max_red integer,is_active boolean,s_at timestamptz,e_at timestamptz,first_order boolean,request_key uuid,code_digest bytea) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE fingerprint bytea; existing promotions.coupons; recipient promotions.customer_coupon_codes; result jsonb; created promotions.coupons; person bigint;
BEGIN
 IF NOT promotions.owns_store(subject,target_store) THEN RETURN NULL; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000' OR code_digest IS NULL OR octet_length(code_digest)<>32
 THEN RETURN '400'::jsonb; END IF;
 fingerprint:=sha256(convert_to(jsonb_build_array(coupon_code,coupon_title,d_type,d_value,d_currency,min_sub,max_red,
  is_active,s_at,e_at,coalesce(first_order,false),encode(code_digest,'hex'))::text,'UTF8'));
 PERFORM pg_advisory_xact_lock(hashtextextended('promotions:bound-coupon:'||target_store::text||':'||request_key::text,0));
 SELECT * INTO existing FROM promotions.coupons WHERE store_id=target_store AND creation_request_id=request_key;
 IF FOUND THEN
  IF existing.creation_fingerprint IS DISTINCT FROM fingerprint THEN RETURN '409'::jsonb; END IF;
  RETURN promotions.coupon_json(existing);
 END IF;
 -- Issuance and revocation lock the person before the code. Use the same
 -- order here, then re-read the code after acquiring the person lock.
 SELECT person_id INTO person FROM promotions.customer_coupon_codes WHERE store_id=target_store AND digest=code_digest;
 IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 PERFORM 1 FROM identity.people WHERE id=person FOR UPDATE;
 SELECT * INTO recipient FROM promotions.customer_coupon_codes WHERE store_id=target_store AND digest=code_digest FOR UPDATE;
 IF NOT FOUND OR recipient.consumed_at IS NOT NULL OR recipient.revoked_at IS NOT NULL
  OR recipient.expires_at<=clock_timestamp() THEN RETURN '409'::jsonb; END IF;
 result:=promotions.create_store_coupon_with_eligibility(subject,target_store,coupon_code,coupon_title,d_type,d_value,
  d_currency,min_sub,max_red,is_active,s_at,e_at,first_order);
 IF result IS NULL THEN RETURN NULL; END IF;
 UPDATE promotions.coupons SET bound_person_id=recipient.person_id,creation_request_id=request_key,creation_fingerprint=fingerprint
 WHERE id=(result->>'id')::bigint RETURNING * INTO created;
 UPDATE promotions.customer_coupon_codes SET consumed_at=clock_timestamp() WHERE person_id=recipient.person_id AND store_id=target_store;
 RETURN promotions.coupon_json(created);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.create_bound_store_coupon(subject uuid,target_store bigint,coupon_code text,coupon_title text,d_type text,d_value bigint,d_currency text,min_sub bigint,max_red integer,is_active boolean,s_at timestamptz,e_at timestamptz,first_order boolean,request_key uuid,code_digest bytea) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.create_bound_store_coupon(subject uuid,target_store bigint,coupon_code text,coupon_title text,d_type text,d_value bigint,d_currency text,min_sub bigint,max_red integer,is_active boolean,s_at timestamptz,e_at timestamptz,first_order boolean,request_key uuid,code_digest bytea) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.guard_bound_coupon_redemption() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE bound bigint; buyer bigint;
BEGIN
 SELECT bound_person_id INTO bound FROM promotions.coupons WHERE id=NEW.coupon_id;
 IF bound IS NULL THEN RETURN NEW; END IF;
 SELECT customer_person_id INTO buyer FROM commerce.orders WHERE id=NEW.order_id AND store_id=NEW.store_id;
 IF buyer IS DISTINCT FROM bound THEN RAISE EXCEPTION 'Coupon unavailable' USING ERRCODE='40001'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.guard_bound_coupon_redemption() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.guard_private_coupon_campaign() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE bound bigint;
BEGIN
 SELECT bound_person_id INTO bound FROM promotions.coupons WHERE id=NEW.coupon_id AND store_id=NEW.store_id FOR SHARE;
 IF bound IS NOT NULL THEN RAISE EXCEPTION 'Customer-bound coupons are private' USING ERRCODE='40001'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.guard_private_coupon_campaign() FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.coupon_json(c promotions.coupons) RETURNS jsonb
 LANGUAGE sql IMMUTABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',c.id,'storeId',c.store_id,'code',c.code,'title',c.title,
  'discountType',c.discount_type,'discountValue',c.discount_value,'currency',c.currency,
  'minSubtotalMinor',c.min_subtotal_minor,'maxRedemptions',c.max_redemptions,'redeemedCount',c.redeemed_count,
  'fundingSource',c.funding_source,'active',c.active,'startsAt',c.starts_at,'expiresAt',c.expires_at,
  'revision',c.revision,'createdAt',c.created_at,'updatedAt',c.updated_at,'firstOrderOnly',c.first_order_only,
  'customerBound',c.bound_person_id IS NOT NULL);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.coupon_json(c promotions.coupons) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.validate_coupon_for_person(target_store bigint,coupon_code text,subtotal_minor bigint,order_currency text,person bigint) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE c promotions.coupons; result jsonb;
BEGIN
 IF subtotal_minor IS NULL OR subtotal_minor<0 OR order_currency IS NULL OR order_currency !~ '^[A-Z]{3}$' THEN
  RETURN jsonb_build_object('valid',false,'reason','invalid_subtotal','discountMinor',0,'finalSubtotalMinor',coalesce(subtotal_minor,0)); END IF;
 IF NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=target_store) THEN
  RETURN jsonb_build_object('valid',false,'reason','store_unavailable','discountMinor',0,'finalSubtotalMinor',subtotal_minor); END IF;
 SELECT * INTO c FROM promotions.coupons k WHERE k.store_id=target_store AND k.code=upper(btrim(coalesce(coupon_code,'')));
 IF NOT FOUND OR (c.bound_person_id IS NOT NULL AND c.bound_person_id IS DISTINCT FROM person)
  OR (c.first_order_only AND NOT promotions.first_order_eligible(person,target_store,'store')) THEN
  RETURN jsonb_build_object('valid',false,'reason','not_found','discountMinor',0,'finalSubtotalMinor',subtotal_minor); END IF;
 IF EXISTS(SELECT FROM promotions.campaigns WHERE store_id=target_store AND coupon_id=c.id) THEN
  RETURN jsonb_build_object('valid',false,'reason','public_automatic','discountMinor',0,'finalSubtotalMinor',subtotal_minor); END IF;
 result:=promotions.evaluate_coupon_at(c,subtotal_minor,order_currency,statement_timestamp());
 RETURN result||jsonb_build_object('firstOrderOnly',c.first_order_only,'customerBound',c.bound_person_id IS NOT NULL);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.validate_coupon_for_person(target_store bigint,coupon_code text,subtotal_minor bigint,order_currency text,person bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.validate_store_coupon(target_store bigint,coupon_code text,subtotal_minor bigint,order_currency text) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT promotions.validate_coupon_for_person(target_store,coupon_code,subtotal_minor,order_currency,NULL);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.validate_store_coupon(target_store bigint,coupon_code text,subtotal_minor bigint,order_currency text) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.validate_store_coupon(target_store bigint,coupon_code text,subtotal_minor bigint,order_currency text) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.customer_coupon_validation(subject uuid,target_store bigint,code text,subtotal bigint,curr text) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE person bigint;
BEGIN
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject;
 IF NOT FOUND THEN RETURN '401'::jsonb; END IF;
 RETURN promotions.validate_coupon_for_person(target_store,code,subtotal,curr,person);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.customer_coupon_validation(subject uuid,target_store bigint,code text,subtotal bigint,curr text) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.customer_coupon_validation(subject uuid,target_store bigint,code text,subtotal bigint,curr text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.keep_coupon_binding() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF OLD.bound_person_id IS NOT NULL AND (NEW.bound_person_id IS DISTINCT FROM OLD.bound_person_id
  OR NEW.creation_request_id IS DISTINCT FROM OLD.creation_request_id OR NEW.creation_fingerprint IS DISTINCT FROM OLD.creation_fingerprint)
 THEN RAISE EXCEPTION 'Coupon binding is immutable' USING ERRCODE='23514'; END IF;
 IF OLD.bound_person_id IS NULL AND NEW.bound_person_id IS NOT NULL AND
  (EXISTS(SELECT FROM promotions.campaigns WHERE coupon_id=OLD.id)
   OR EXISTS(SELECT FROM promotions.order_redemptions WHERE coupon_id=OLD.id))
 THEN RAISE EXCEPTION 'Used coupon cannot be bound' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.keep_coupon_binding() FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.best_customer_public_discount(target_store bigint,subtotal_minor bigint,curr text,at_time timestamptz,person bigint) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 WITH eligibility AS MATERIALIZED (SELECT promotions.first_order_eligible(person,target_store,'store') eligible)
 SELECT jsonb_build_object('campaignId',c.id,'code',k.code,'title',k.title,'fundingSource',k.funding_source,
  'firstOrderOnly',k.first_order_only,'discountMinor',(e.result->>'discountMinor')::bigint,
  'finalSubtotalMinor',(e.result->>'finalSubtotalMinor')::bigint)
 FROM promotions.campaigns c JOIN promotions.coupons k ON k.id=c.coupon_id AND k.store_id=c.store_id
 CROSS JOIN eligibility CROSS JOIN LATERAL (SELECT promotions.evaluate_coupon_at(k,subtotal_minor,curr,at_time) result) e
 WHERE c.store_id=target_store AND k.bound_person_id IS NULL AND promotions.campaign_available(c,at_time)
 AND (NOT k.first_order_only OR eligibility.eligible)
 AND e.result->>'valid'='true' AND (e.result->>'discountMinor')::bigint>0
 AND (c.budget_cap_minor IS NULL OR (c.budget_currency=curr
  AND (e.result->>'discountMinor')::bigint<=c.budget_cap_minor-c.spent_minor))
 ORDER BY (e.result->>'discountMinor')::bigint DESC,c.id ASC LIMIT 1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.best_customer_public_discount(target_store bigint,subtotal_minor bigint,curr text,at_time timestamptz,person bigint) FROM PUBLIC;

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
  WHERE k.bound_person_id IS NULL AND promotions.campaign_available(c,statement_timestamp());
