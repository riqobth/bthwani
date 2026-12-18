-- +goose Up
CREATE TABLE discovery.store_ratings (
 order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 customer_id bigint NOT NULL REFERENCES identity.people(id),
 score integer NOT NULL CHECK (score BETWEEN 1 AND 5),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX store_ratings_store_idx ON discovery.store_ratings(store_id);
REVOKE ALL ON discovery.store_ratings FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION discovery.order_store_rating(subject uuid,target bigint,desired integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; o commerce.orders%ROWTYPE; rating discovery.store_ratings%ROWTYPE;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO o FROM commerce.orders WHERE id=target AND customer_person_id=actor FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF o.status<>'completed' THEN RETURN '409'::jsonb; END IF;
 IF desired IS NOT NULL THEN
  IF desired NOT BETWEEN 1 AND 5 THEN RETURN '400'::jsonb; END IF;
  INSERT INTO discovery.store_ratings(order_id,store_id,customer_id,score) VALUES(o.id,o.store_id,actor,desired)
   ON CONFLICT(order_id) DO NOTHING;
 END IF;
 SELECT * INTO rating FROM discovery.store_ratings WHERE order_id=o.id;
 IF desired IS NOT NULL AND rating.score IS DISTINCT FROM desired THEN RETURN '409'::jsonb; END IF;
 RETURN jsonb_build_object('orderId',o.id,'storeId',o.store_id,'score',rating.score);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION discovery.store_rating(target bigint) RETURNS jsonb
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
REVOKE ALL ON FUNCTION discovery.order_store_rating(uuid,bigint,integer),discovery.store_rating(bigint) FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION discovery.order_store_rating(uuid,bigint,integer),discovery.store_rating(bigint) TO scope_runtime;
