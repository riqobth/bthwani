-- +goose Up
-- Lock the actor before the policy heads, matching the order of other writers.
-- The returned numeric JSON values denote errors and are never successful policies.
-- +goose StatementBegin
CREATE FUNCTION merchants.delivery_threshold_operator_actor(subject uuid) RETURNS bigint
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE person bigint; actor bigint;
BEGIN
 SELECT p.id INTO person FROM identity.people p JOIN identity.identity_links l ON l.person_id=p.id
  WHERE l.provider_subject=subject FOR KEY SHARE OF p;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT o.person_id INTO actor FROM identity.identity_links l JOIN operators.operators o
  ON o.person_id=l.person_id AND o.state='active'
  WHERE l.provider_subject=subject AND l.person_id=person FOR SHARE OF l,o;
 RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.delivery_threshold_operator_actor(subject uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.delivery_threshold_store_actor(subject uuid,target_store bigint) RETURNS bigint
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE person bigint; actor bigint;
BEGIN
 SELECT p.id INTO person FROM identity.people p JOIN identity.identity_links l ON l.person_id=p.id
  WHERE l.provider_subject=subject FOR KEY SHARE OF p;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT m.person_id INTO actor FROM merchants.store_owners o
  JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
  JOIN identity.identity_links l ON l.person_id=m.person_id
  JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
  WHERE o.store_id=target_store AND l.provider_subject=subject AND m.person_id=person
  FOR SHARE OF o,m,l,g;
 RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.delivery_threshold_store_actor(subject uuid,target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.delivery_threshold_platform_json(version bigint) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('version',coalesce(p.version,0),
  'allowStoreMinimum',coalesce(p.allow_store_minimum,false),
  'allowStoreFreeThreshold',coalesce(p.allow_store_free_threshold,false))
 FROM (SELECT version AS wanted) x LEFT JOIN merchants.delivery_threshold_platform_policies p ON p.version=x.wanted;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.delivery_threshold_platform_json(version bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.operator_delivery_threshold_policy(subject uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE v bigint;
BEGIN
 IF merchants.delivery_threshold_operator_actor(subject) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT version INTO v FROM merchants.delivery_threshold_platform_head WHERE singleton;
 IF NOT FOUND THEN RAISE EXCEPTION 'Missing delivery threshold policy head'; END IF;
 RETURN merchants.delivery_threshold_platform_json(v);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.operator_delivery_threshold_policy(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.operator_delivery_threshold_policy(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.publish_delivery_threshold_policy(subject uuid,request_key uuid,expected_version bigint,allow_store_minimum boolean,allow_store_free_threshold boolean) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; current_version bigint; prior merchants.delivery_threshold_platform_policies%ROWTYPE; v bigint;
BEGIN
 actor:=merchants.delivery_threshold_operator_actor(subject);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR expected_version IS NULL OR expected_version NOT BETWEEN 0 AND 9007199254740990
  OR allow_store_minimum IS NULL OR allow_store_free_threshold IS NULL THEN RETURN '400'::jsonb; END IF;
 SELECT coalesce(h.version,0) INTO current_version FROM merchants.delivery_threshold_platform_head h
  WHERE h.singleton FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Missing delivery threshold policy head'; END IF;
 SELECT * INTO prior FROM merchants.delivery_threshold_platform_policies p WHERE p.request_id=request_key;
 IF FOUND THEN
  IF (prior.actor_id,prior.previous_version,prior.allow_store_minimum,prior.allow_store_free_threshold)
   IS DISTINCT FROM (actor,expected_version,allow_store_minimum,allow_store_free_threshold) THEN RETURN '409'::jsonb; END IF;
  RETURN merchants.delivery_threshold_platform_json(prior.version);
 END IF;
 IF current_version<>expected_version THEN RETURN '409'::jsonb; END IF;
 v:=current_version+1;
 INSERT INTO merchants.delivery_threshold_platform_policies(version,request_id,previous_version,actor_id,
  allow_store_minimum,allow_store_free_threshold)
 VALUES(v,request_key,expected_version,actor,allow_store_minimum,allow_store_free_threshold);
 UPDATE merchants.delivery_threshold_platform_head SET version=v WHERE singleton;
 RETURN merchants.delivery_threshold_platform_json(v);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.publish_delivery_threshold_policy(subject uuid,request_key uuid,expected_version bigint,allow_store_minimum boolean,allow_store_free_threshold boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.publish_delivery_threshold_policy(subject uuid,request_key uuid,expected_version bigint,allow_store_minimum boolean,allow_store_free_threshold boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.store_delivery_threshold_json(target_store bigint,store_version bigint,platform_version bigint) RETURNS jsonb
 LANGUAGE plpgsql STABLE SET search_path TO 'pg_catalog' AS $$
DECLARE p merchants.store_delivery_threshold_policies%ROWTYPE; platform jsonb; allow_min boolean; allow_free boolean;
BEGIN
 platform:=merchants.delivery_threshold_platform_json(platform_version);
 allow_min:=(platform->>'allowStoreMinimum')::boolean;
 allow_free:=(platform->>'allowStoreFreeThreshold')::boolean;
 SELECT * INTO p FROM merchants.store_delivery_threshold_policies
  WHERE store_id=target_store AND version=store_version;
 RETURN jsonb_build_object('storeId',target_store,'version',coalesce(p.version,0),
  'platformVersion',coalesce(platform_version,0),'allowStoreMinimum',allow_min,
  'allowStoreFreeThreshold',allow_free,'currency',p.currency,'minimumMinor',p.minimum_minor,
  'freeThresholdMinor',p.free_threshold_minor,
  'effectiveMinimumMinor',CASE WHEN allow_min AND NOT EXISTS(
   SELECT FROM merchants.delivery_threshold_platform_policies h WHERE h.version>p.platform_version
    AND h.version<=store_delivery_threshold_json.platform_version AND NOT h.allow_store_minimum)
   THEN p.minimum_minor END,
  'effectiveFreeThresholdMinor',CASE WHEN allow_free AND NOT EXISTS(
   SELECT FROM merchants.delivery_threshold_platform_policies h WHERE h.version>p.platform_version
    AND h.version<=store_delivery_threshold_json.platform_version AND NOT h.allow_store_free_threshold)
   THEN p.free_threshold_minor END);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.store_delivery_threshold_json(target_store bigint,store_version bigint,platform_version bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.owner_store_delivery_thresholds(subject uuid,target_store bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE sv bigint; pv bigint;
BEGIN
 IF merchants.delivery_threshold_store_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 -- Read both heads in one snapshot while a Store or platform publication may be in flight.
 SELECT h.version,(SELECT max(p.version) FROM merchants.store_delivery_threshold_policies p
   WHERE p.store_id=target_store) INTO pv,sv
 FROM merchants.delivery_threshold_platform_head h WHERE h.singleton;
 IF NOT FOUND THEN RAISE EXCEPTION 'Missing delivery threshold policy head'; END IF;
 RETURN merchants.store_delivery_threshold_json(target_store,sv,pv);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.owner_store_delivery_thresholds(subject uuid,target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.owner_store_delivery_thresholds(subject uuid,target_store bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.save_store_delivery_thresholds(subject uuid,target_store bigint,request_key uuid,expected_version bigint,expected_platform_version bigint,currency text,minimum_minor bigint,free_threshold_minor bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; current_version bigint; pv bigint; platform jsonb;
 prior merchants.store_delivery_threshold_policies%ROWTYPE;
BEGIN
 actor:=merchants.delivery_threshold_store_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR expected_version IS NULL OR expected_version NOT BETWEEN 0 AND 9007199254740990
  OR expected_platform_version IS NULL OR expected_platform_version NOT BETWEEN 0 AND 9007199254740991
  OR (minimum_minor IS NOT NULL AND minimum_minor NOT BETWEEN 0 AND 9007199254740991)
  OR (free_threshold_minor IS NOT NULL AND free_threshold_minor NOT BETWEEN 0 AND 9007199254740991)
  OR ((minimum_minor IS NULL AND free_threshold_minor IS NULL) AND currency IS NOT NULL)
  OR ((minimum_minor IS NOT NULL OR free_threshold_minor IS NOT NULL) AND
      (currency IS NULL OR currency !~ '^[A-Z]{3}$')) THEN RETURN '400'::jsonb; END IF;
 -- A request key is global to the actor, including across Store scopes.
 PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.delivery-threshold:'||actor::text||':'||request_key::text,0));
 -- Serialize threshold writes without blocking unrelated Store or catalog updates.
 PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.delivery-threshold.store:'||target_store::text,0));
 SELECT version INTO pv FROM merchants.delivery_threshold_platform_head WHERE singleton FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Missing delivery threshold policy head'; END IF;
 SELECT * INTO prior FROM merchants.store_delivery_threshold_policies p
  WHERE p.actor_id=actor AND p.request_id=request_key;
 IF FOUND THEN
  IF (prior.store_id,prior.previous_version,prior.platform_version,prior.currency,prior.minimum_minor,prior.free_threshold_minor)
   IS DISTINCT FROM (target_store,expected_version,expected_platform_version,currency,minimum_minor,free_threshold_minor)
  THEN RETURN '409'::jsonb; END IF;
  RETURN merchants.store_delivery_threshold_json(target_store,prior.version,pv);
 END IF;
 SELECT coalesce(max(p.version),0) INTO current_version FROM merchants.store_delivery_threshold_policies p
  WHERE p.store_id=target_store;
 IF current_version<>expected_version OR coalesce(pv,0)<>expected_platform_version THEN RETURN '409'::jsonb; END IF;
 -- The repository accepts three-letter currency codes for Store Offers. Scope
 -- this amount to a currency actually present in this Store's catalog.
 IF currency IS NOT NULL AND NOT EXISTS(SELECT FROM catalog.store_items i
  WHERE i.store_id=target_store AND i.currency=save_store_delivery_thresholds.currency) THEN RETURN '400'::jsonb; END IF;
 platform:=merchants.delivery_threshold_platform_json(pv);
 IF pv IS NULL OR (minimum_minor IS NOT NULL AND NOT (platform->>'allowStoreMinimum')::boolean)
  OR (free_threshold_minor IS NOT NULL AND NOT (platform->>'allowStoreFreeThreshold')::boolean)
 THEN RETURN '409'::jsonb; END IF;
 INSERT INTO merchants.store_delivery_threshold_policies(store_id,version,request_id,previous_version,actor_id,
  platform_version,currency,minimum_minor,free_threshold_minor)
 VALUES(target_store,current_version+1,request_key,expected_version,actor,pv,currency,minimum_minor,free_threshold_minor);
 RETURN merchants.store_delivery_threshold_json(target_store,current_version+1,pv);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.save_store_delivery_thresholds(subject uuid,target_store bigint,request_key uuid,expected_version bigint,expected_platform_version bigint,currency text,minimum_minor bigint,free_threshold_minor bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.save_store_delivery_thresholds(subject uuid,target_store bigint,request_key uuid,expected_version bigint,expected_platform_version bigint,currency text,minimum_minor bigint,free_threshold_minor bigint) TO scope_runtime;
