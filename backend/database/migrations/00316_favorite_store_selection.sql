-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION discovery.select_favorites(subject uuid,before_id bigint,wanted bigint[])
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF wanted IS NOT NULL AND (before_id IS NOT NULL OR cardinality(wanted) NOT BETWEEN 1 AND 50
  OR EXISTS(SELECT FROM unnest(wanted) id WHERE id IS NULL OR id NOT BETWEEN 1 AND 9007199254740991)
  OR (SELECT count(DISTINCT id) FROM unnest(wanted) id)<>cardinality(wanted)) THEN
  RETURN '400'::jsonb;
 END IF;
 WITH page AS MATERIALIZED (
  SELECT f.store_id,s.name FROM discovery.store_favorites f JOIN merchants.direct_stores s ON s.id=f.store_id
  WHERE f.customer_id=actor AND (before_id IS NULL OR f.store_id<before_id)
   AND (wanted IS NULL OR f.store_id=ANY(wanted)) ORDER BY f.store_id DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(jsonb_build_object('storeId',store_id,'name',name) ORDER BY store_id DESC)
 FROM (SELECT * FROM page ORDER BY store_id DESC LIMIT 50) p),'[]'::jsonb),'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.select_favorites(uuid,bigint,bigint[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION discovery.select_favorites(uuid,bigint,bigint[]) TO scope_runtime;

-- Old API builds continue reading through the original signature.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION discovery.list_favorites(subject uuid,before_id bigint)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT discovery.select_favorites(subject,before_id,NULL);
$$;
-- +goose StatementEnd

-- +goose Down
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION discovery.list_favorites(subject uuid,before_id bigint)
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
DROP FUNCTION discovery.select_favorites(uuid,bigint,bigint[]);
