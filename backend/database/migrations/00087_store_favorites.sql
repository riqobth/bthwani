-- +goose Up
CREATE SCHEMA discovery;
REVOKE ALL ON SCHEMA discovery FROM PUBLIC;
GRANT USAGE ON SCHEMA discovery TO scope_runtime;
CREATE TABLE discovery.store_favorites (
 customer_id bigint NOT NULL REFERENCES identity.people(id),
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 saved_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(customer_id,store_id)
);
REVOKE ALL ON discovery.store_favorites FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION discovery.favorite_state(subject uuid,target bigint,desired boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; saved boolean;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF desired IS TRUE THEN
  IF NOT EXISTS(SELECT 1 FROM merchants.direct_stores WHERE id=target) THEN RETURN '404'::jsonb; END IF;
  INSERT INTO discovery.store_favorites(customer_id,store_id) VALUES(actor,target) ON CONFLICT DO NOTHING;
 ELSIF desired IS FALSE THEN
  DELETE FROM discovery.store_favorites WHERE customer_id=actor AND store_id=target;
 ELSE
  IF NOT EXISTS(SELECT 1 FROM merchants.direct_stores WHERE id=target) THEN RETURN '404'::jsonb; END IF;
 END IF;
 SELECT EXISTS(SELECT 1 FROM discovery.store_favorites WHERE customer_id=actor AND store_id=target) INTO saved;
 RETURN jsonb_build_object('storeId',target,'saved',saved);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION discovery.list_favorites(subject uuid,before_id bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (
 SELECT f.store_id,s.name FROM discovery.store_favorites f JOIN merchants.direct_stores s ON s.id=f.store_id
 WHERE f.customer_id=actor AND (before_id IS NULL OR f.store_id<before_id) ORDER BY f.store_id DESC LIMIT 51)
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(jsonb_build_object('storeId',store_id,'name',name) ORDER BY store_id DESC)
 FROM (SELECT * FROM page ORDER BY store_id DESC LIMIT 50) p),'[]'::jsonb),'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.favorite_state(uuid,bigint,boolean),discovery.list_favorites(uuid,bigint) FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION discovery.favorite_state(uuid,bigint,boolean),discovery.list_favorites(uuid,bigint) TO scope_runtime;
