-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION merchants.lock_store_preparation_estimate(store_id bigint) RETURNS void
 LANGUAGE sql VOLATILE SET search_path TO 'pg_catalog' AS $$
 SELECT pg_advisory_xact_lock(hashtextextended('bthwani.store-preparation-estimate:'||store_id::text,0));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.lock_store_preparation_estimate(store_id bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.store_preparation_estimate_actor(subject uuid,store_id bigint) RETURNS bigint
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; person bigint;
BEGIN
 -- Checkout locks the Customer Person first. Acquire the same canonical lock
 -- before any Store estimate lock or actor foreign-key check.
 SELECT p.id INTO person FROM identity.people p JOIN identity.identity_links l ON l.person_id=p.id
 WHERE l.provider_subject=subject FOR KEY SHARE OF p FOR SHARE OF l;
 IF NOT FOUND THEN RETURN NULL; END IF;
 -- Owners and explicitly granted managers may maintain Store settings.
 SELECT m.person_id INTO actor FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=store_preparation_estimate_actor.store_id AND m.person_id=person FOR SHARE OF o,m,l,g;
 IF FOUND THEN RETURN actor; END IF;
 SELECT l.person_id INTO actor FROM identity.identity_links l
 JOIN identity.store_staff_grants g ON g.person_id=l.person_id AND g.store_id=store_preparation_estimate_actor.store_id
  AND g.role='manager' AND g.revoked_at IS NULL
 JOIN merchants.store_owners o ON o.store_id=g.store_id
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 WHERE l.provider_subject=subject AND l.person_id=person FOR SHARE OF l,g,o,m;
 RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.store_preparation_estimate_actor(subject uuid,store_id bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.preparation_estimate_json(store_id bigint,revision bigint,minutes integer) RETURNS jsonb
 LANGUAGE sql IMMUTABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('storeId',store_id,'revision',coalesce(revision,0)::text,'minutes',minutes);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.preparation_estimate_json(store_id bigint,revision bigint,minutes integer) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.owner_store_preparation_estimate(subject uuid,store_id bigint) RETURNS jsonb
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE v merchants.store_preparation_estimates%ROWTYPE;
BEGIN
 IF merchants.store_preparation_estimate_actor(subject,store_id) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO v FROM merchants.store_preparation_estimates e
 WHERE e.store_id=owner_store_preparation_estimate.store_id ORDER BY e.revision DESC LIMIT 1;
 RETURN merchants.preparation_estimate_json(store_id,v.revision,v.minutes);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.owner_store_preparation_estimate(subject uuid,store_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.owner_store_preparation_estimate(subject uuid,store_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.save_store_preparation_estimate(subject uuid,store_id bigint,request_key uuid,expected_revision bigint,minutes integer) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; v merchants.store_preparation_estimates%ROWTYPE; current_revision bigint;
BEGIN
 actor:=merchants.store_preparation_estimate_actor(subject,store_id);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR expected_revision IS NULL OR expected_revision NOT BETWEEN 0 AND 9007199254740990
  OR (minutes IS NOT NULL AND minutes<1) THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.store-preparation-estimate.request:'||request_key::text,0));
 PERFORM merchants.lock_store_preparation_estimate(store_id);
 SELECT * INTO v FROM merchants.store_preparation_estimates e WHERE e.request_id=request_key;
 IF FOUND THEN
  IF (v.store_id,v.actor_id,v.revision,v.minutes) IS DISTINCT FROM (store_id,actor,expected_revision+1,minutes)
  THEN RETURN '409'::jsonb; END IF;
  RETURN merchants.preparation_estimate_json(v.store_id,v.revision,v.minutes);
 END IF;
 SELECT coalesce(max(e.revision),0) INTO current_revision FROM merchants.store_preparation_estimates e
 WHERE e.store_id=save_store_preparation_estimate.store_id;
 IF current_revision<>expected_revision THEN RETURN '409'::jsonb; END IF;
 INSERT INTO merchants.store_preparation_estimates(store_id,revision,request_id,actor_id,minutes)
 VALUES(store_id,current_revision+1,request_key,actor,minutes) RETURNING * INTO v;
 RETURN merchants.preparation_estimate_json(v.store_id,v.revision,v.minutes);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.save_store_preparation_estimate(subject uuid,store_id bigint,request_key uuid,expected_revision bigint,minutes integer) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.save_store_preparation_estimate(subject uuid,store_id bigint,request_key uuid,expected_revision bigint,minutes integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.preserve_store_preparation_estimate() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 RAISE EXCEPTION 'Store preparation estimate history is immutable' USING ERRCODE='23514';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.preserve_store_preparation_estimate() FROM PUBLIC;
