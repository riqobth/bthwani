-- +goose Up
CREATE TABLE finance.platform_offer_versions (
 id uuid PRIMARY KEY, store_id bigint NOT NULL REFERENCES merchants.stores(id),
 coupon_id bigint NOT NULL UNIQUE REFERENCES promotions.coupons(id),
 campaign_id bigint NOT NULL UNIQUE REFERENCES promotions.campaigns(id),
 currency text NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 budget_minor bigint NOT NULL CHECK(budget_minor BETWEEN 1 AND 9007199254740991),
 proposed_by bigint NOT NULL REFERENCES identity.people(id), created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE finance.platform_offer_consents (
 version_id uuid PRIMARY KEY REFERENCES finance.platform_offer_versions(id),
 person_id bigint NOT NULL REFERENCES identity.people(id), generation bigint NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE finance.platform_offer_activations (
 version_id uuid PRIMARY KEY REFERENCES finance.platform_offer_versions(id),
 request_id uuid NOT NULL UNIQUE, person_id bigint NOT NULL REFERENCES identity.people(id),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE finance.platform_offer_revocations (
 version_id uuid PRIMARY KEY REFERENCES finance.platform_offer_versions(id),
 request_id uuid NOT NULL UNIQUE, person_id bigint NOT NULL REFERENCES identity.people(id),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE finance.platform_offer_allocations (
 order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
 version_id uuid NOT NULL REFERENCES finance.platform_offer_versions(id),
 merchant_id bigint NOT NULL REFERENCES merchants.merchants(id),
 currency text NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 amount_minor bigint NOT NULL CHECK(amount_minor BETWEEN 1 AND 9007199254740991)
);
CREATE TABLE finance.platform_offer_refunds (
 refund_entry_id bigint PRIMARY KEY REFERENCES finance.journal_entries(id),
 order_id bigint NOT NULL REFERENCES finance.platform_offer_allocations(order_id),
 amount_minor bigint NOT NULL CHECK(amount_minor>=0),
 funding_entry_id bigint UNIQUE REFERENCES finance.journal_entries(id),
 CHECK((amount_minor=0)=(funding_entry_id IS NULL))
);

-- +goose StatementBegin
CREATE FUNCTION finance.platform_offer_operator(subject uuid) RETURNS bigint
 LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT o.person_id FROM identity.identity_links l JOIN operators.operators o
 ON o.person_id=l.person_id AND o.state='active' WHERE l.provider_subject=subject FOR SHARE OF l,o;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.platform_offer_operator(subject uuid) FROM PUBLIC;
-- +goose StatementBegin
CREATE FUNCTION finance.platform_offer_owner(subject uuid,target_store bigint) RETURNS bigint
 LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT m.person_id FROM merchants.store_owners o JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target_store FOR SHARE OF o,m,l,g;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.platform_offer_owner(subject uuid,target_store bigint) FROM PUBLIC;
-- +goose StatementBegin
CREATE FUNCTION finance.platform_offer_available(coupon bigint,curr text) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT EXISTS(SELECT FROM finance.platform_offer_versions v
 JOIN finance.platform_offer_consents c ON c.version_id=v.id
 JOIN finance.platform_offer_activations a ON a.version_id=v.id
 JOIN merchants.store_owners o ON o.store_id=v.store_id
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.person_id=c.person_id AND m.state='active'
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE v.coupon_id=coupon AND (curr IS NULL OR v.currency=curr)
 AND c.generation=finance.store_ownership_generation(v.store_id)
 AND NOT EXISTS(SELECT FROM finance.platform_offer_revocations r WHERE r.version_id=v.id));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.platform_offer_available(coupon bigint,curr text) FROM PUBLIC;
-- +goose StatementBegin
CREATE FUNCTION finance.propose_platform_offer(subject uuid,target_store bigint,request_key uuid,offer_code text,offer_title text,kind text,value bigint,curr text,minimum bigint,cap bigint,starts timestamptz,ends timestamptz) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; prior finance.platform_offer_versions%ROWTYPE; result jsonb; c promotions.coupons%ROWTYPE;
 camp promotions.campaigns%ROWTYPE;
BEGIN
 actor:=finance.platform_offer_operator(subject);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000' OR target_store IS NULL
 OR NOT EXISTS(SELECT FROM merchants.stores WHERE id=target_store) OR offer_code IS NULL OR offer_code !~ '^[A-Z0-9_-]{3,32}$'
 OR offer_title IS NULL OR offer_title<>btrim(offer_title) OR char_length(offer_title) NOT BETWEEN 1 AND 80 OR offer_title ~ '[[:cntrl:]]'
 OR kind IS NULL OR kind NOT IN ('fixed_minor','percent_bps') OR value IS NULL OR value NOT BETWEEN 1 AND 9007199254740991
 OR (kind='percent_bps' AND value>10000) OR curr IS NULL OR curr !~ '^[A-Z]{3}$'
 OR minimum IS NULL OR minimum NOT BETWEEN 0 AND 9007199254740991 OR cap IS NULL OR cap NOT BETWEEN 1 AND 9007199254740991
 OR starts IS NULL OR ends IS NULL OR ends<=starts THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('finance:platform-offer-request:'||request_key::text,0));
 SELECT * INTO prior FROM finance.platform_offer_versions WHERE id=request_key;
 IF FOUND THEN
  SELECT * INTO c FROM promotions.coupons WHERE id=prior.coupon_id;
  SELECT * INTO camp FROM promotions.campaigns WHERE id=prior.campaign_id;
  IF (prior.store_id,prior.currency,prior.budget_minor,prior.proposed_by,c.code,c.title,c.discount_type,c.discount_value,
      c.min_subtotal_minor,c.starts_at,c.expires_at)
  IS DISTINCT FROM (target_store,curr,cap,actor,offer_code,offer_title,kind,value,minimum,starts,ends)
  THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('versionId',prior.id,'couponId',prior.coupon_id,'campaignId',prior.campaign_id);
 END IF;
 IF ends<=clock_timestamp() THEN RETURN '400'::jsonb; END IF;
 IF EXISTS(SELECT FROM promotions.coupons WHERE store_id=target_store AND code=offer_code) THEN RETURN '409'::jsonb; END IF;
 result:=promotions.create_platform_offer(target_store,offer_code,offer_title,kind,value,curr,minimum,cap,starts,ends);
 INSERT INTO finance.platform_offer_versions(id,store_id,coupon_id,campaign_id,currency,budget_minor,proposed_by)
 VALUES(request_key,target_store,(result->>'couponId')::bigint,(result->>'campaignId')::bigint,curr,cap,actor);
 RETURN result||jsonb_build_object('versionId',request_key);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.propose_platform_offer(subject uuid,target_store bigint,request_key uuid,offer_code text,offer_title text,kind text,value bigint,curr text,minimum bigint,cap bigint,starts timestamptz,ends timestamptz) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.propose_platform_offer(subject uuid,target_store bigint,request_key uuid,offer_code text,offer_title text,kind text,value bigint,curr text,minimum bigint,cap bigint,starts timestamptz,ends timestamptz) TO scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION finance.consent_platform_offer(subject uuid,target_store bigint,version uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; v finance.platform_offer_versions%ROWTYPE; c finance.platform_offer_consents%ROWTYPE;
BEGIN
 actor:=finance.platform_offer_owner(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO v FROM finance.platform_offer_versions WHERE id=version AND store_id=target_store;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM promotions.coupons WHERE id=v.coupon_id FOR UPDATE;
 SELECT * INTO c FROM finance.platform_offer_consents WHERE version_id=version;
 IF FOUND THEN
  IF c.person_id<>actor OR c.generation<>finance.store_ownership_generation(target_store) THEN RETURN '409'::jsonb; END IF;
 ELSE
  INSERT INTO finance.platform_offer_consents(version_id,person_id,generation)
  VALUES(version,actor,finance.store_ownership_generation(target_store));
 END IF;
 RETURN jsonb_build_object('versionId',version);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.consent_platform_offer(subject uuid,target_store bigint,version uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.consent_platform_offer(subject uuid,target_store bigint,version uuid) TO scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION finance.activate_platform_offer(subject uuid,version uuid,request_key uuid,enable boolean) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; v finance.platform_offer_versions%ROWTYPE; c finance.platform_offer_consents%ROWTYPE;
 a finance.platform_offer_activations%ROWTYPE; r finance.platform_offer_revocations%ROWTYPE;
BEGIN
 actor:=finance.platform_offer_operator(subject);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000' OR enable IS NULL THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO v FROM finance.platform_offer_versions WHERE id=version;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('finance:platform-offer-action:'||request_key::text,0));
 PERFORM 1 FROM promotions.coupons WHERE id=v.coupon_id FOR UPDATE;
 SELECT * INTO a FROM finance.platform_offer_activations WHERE request_id= request_key;
 IF FOUND THEN
  IF a.version_id<>version OR a.person_id<>actor OR NOT enable THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('versionId',version);
 END IF;
 SELECT * INTO r FROM finance.platform_offer_revocations WHERE request_id=request_key;
 IF FOUND THEN
  IF r.version_id<>version OR r.person_id<>actor OR enable THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('versionId',version);
 END IF;
 IF enable THEN
  SELECT * INTO c FROM finance.platform_offer_consents WHERE version_id=version;
  IF NOT FOUND OR c.person_id=actor OR c.generation<>finance.store_ownership_generation(v.store_id)
   OR EXISTS(SELECT FROM finance.platform_offer_activations WHERE version_id=version)
   OR EXISTS(SELECT FROM finance.platform_offer_revocations WHERE version_id=version) THEN RETURN '409'::jsonb; END IF;
  PERFORM 1 FROM merchants.store_owners o JOIN merchants.merchants m ON m.id=o.merchant_id AND m.person_id=c.person_id AND m.state='active'
   JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
   WHERE o.store_id=v.store_id FOR SHARE OF o,m,g;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  INSERT INTO finance.platform_offer_activations(version_id,request_id,person_id) VALUES(version,request_key,actor);
 ELSE
  IF NOT EXISTS(SELECT FROM finance.platform_offer_activations WHERE version_id=version)
   OR EXISTS(SELECT FROM finance.platform_offer_revocations WHERE version_id=version) THEN RETURN '409'::jsonb; END IF;
  INSERT INTO finance.platform_offer_revocations(version_id,request_id,person_id) VALUES(version,request_key,actor);
 END IF;
 RETURN jsonb_build_object('versionId',version);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.activate_platform_offer(subject uuid,version uuid,request_key uuid,enable boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.activate_platform_offer(subject uuid,version uuid,request_key uuid,enable boolean) TO scope_runtime;
