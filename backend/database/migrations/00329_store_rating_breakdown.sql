-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION discovery.store_rating(target bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM merchants.direct_stores WHERE id=target) THEN RETURN '404'::jsonb; END IF;
 SELECT jsonb_build_object('storeId',target,'count',count(*),'total',coalesce(sum(score),0),
  'counts',jsonb_build_array(count(*) FILTER (WHERE score=1),count(*) FILTER (WHERE score=2),
   count(*) FILTER (WHERE score=3),count(*) FILTER (WHERE score=4),count(*) FILTER (WHERE score=5)))
 INTO result FROM discovery.store_ratings WHERE store_id=target;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose Down
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION discovery.store_rating(target bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM merchants.direct_stores WHERE id=target) THEN RETURN '404'::jsonb; END IF;
 SELECT jsonb_build_object('storeId',target,'count',count(*),'total',coalesce(sum(score),0))
 INTO result FROM discovery.store_ratings WHERE store_id=target;
 RETURN result;
END;
$$;
-- +goose StatementEnd
