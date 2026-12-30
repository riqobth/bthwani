-- +goose Up
CREATE TABLE discovery.product_ratings (
 order_id bigint NOT NULL REFERENCES commerce.orders(id),
 product_id bigint NOT NULL REFERENCES catalog.products(id),
 customer_id bigint NOT NULL REFERENCES identity.people(id),
 score integer NOT NULL CHECK(score BETWEEN 1 AND 5),
 revision bigint NOT NULL DEFAULT 1 CHECK(revision>0),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(order_id,product_id)
);
CREATE INDEX product_ratings_product_idx ON discovery.product_ratings(product_id);
CREATE TABLE discovery.product_rating_history (
 order_id bigint NOT NULL, product_id bigint NOT NULL, revision bigint NOT NULL CHECK(revision>0),
 score integer NOT NULL CHECK(score BETWEEN 1 AND 5),
 PRIMARY KEY(order_id,product_id,revision),
 FOREIGN KEY(order_id,product_id) REFERENCES discovery.product_ratings(order_id,product_id)
);

-- +goose StatementBegin
CREATE FUNCTION discovery.order_product_ratings(subject uuid,target bigint,product bigint,desired integer,expected bigint) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; o commerce.orders%ROWTYPE; rating discovery.product_ratings%ROWTYPE; result jsonb;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 SELECT * INTO o FROM commerce.orders WHERE id=target AND customer_person_id=actor FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF o.status<>'completed' THEN RETURN '409'::jsonb; END IF;
 IF desired IS NOT NULL AND (product IS NULL OR desired NOT BETWEEN 1 AND 5)
  OR expected IS NOT NULL AND (desired IS NULL OR expected<1 OR expected>=9223372036854775807)
 THEN RETURN '400'::jsonb; END IF;
 IF desired IS NULL AND (product IS NOT NULL OR expected IS NOT NULL) THEN RETURN '400'::jsonb; END IF;
 IF desired IS NOT NULL THEN
  IF NOT EXISTS(SELECT FROM commerce.effective_order_items WHERE order_id=target AND catalog_product_id=product)
  THEN RETURN '404'::jsonb; END IF;
  IF expected IS NULL THEN
   INSERT INTO discovery.product_ratings(order_id,product_id,customer_id,score)
    VALUES(target,product,actor,desired) ON CONFLICT DO NOTHING;
  END IF;
  SELECT * INTO rating FROM discovery.product_ratings WHERE order_id=target AND product_id=product FOR UPDATE;
  IF NOT FOUND OR rating.customer_id<>actor THEN RETURN '409'::jsonb; END IF;
  IF expected IS NULL THEN
   IF rating.score<>desired THEN RETURN '409'::jsonb; END IF;
  ELSIF rating.revision=expected+1 AND rating.score=desired THEN NULL;
  ELSIF rating.revision<>expected THEN RETURN '409'::jsonb;
  ELSIF rating.score<>desired THEN
   INSERT INTO discovery.product_rating_history VALUES(target,product,rating.revision,rating.score);
   UPDATE discovery.product_ratings SET score=desired,revision=revision+1
    WHERE order_id=target AND product_id=product RETURNING * INTO rating;
  END IF;
 END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('productId',p.product_id,'title',p.title,
  'score',r.score,'revision',r.revision::text) ORDER BY p.product_id),'[]'::jsonb)
 INTO result FROM (
  SELECT catalog_product_id AS product_id,min(title) AS title FROM commerce.effective_order_items
  WHERE order_id=target AND catalog_product_id IS NOT NULL GROUP BY catalog_product_id
 ) p LEFT JOIN discovery.product_ratings r ON r.order_id=target AND r.product_id=p.product_id;
 RETURN jsonb_build_object('orderId',target,'items',result);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.order_product_ratings(subject uuid,target bigint,product bigint,desired integer,expected bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.order_product_ratings(subject uuid,target bigint,product bigint,desired integer,expected bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION discovery.offer_product_rating(target bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce((SELECT jsonb_build_object('offerId',i.id,'productId',v.product_id,'count',count(r.order_id),
  'total',coalesce(sum(r.score),0)) FROM catalog.store_items i
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variants v ON v.id=k.variant_id
 LEFT JOIN discovery.product_ratings r ON r.product_id=v.product_id
 WHERE i.id=target AND catalog.offer_publicly_visible(i.id) GROUP BY i.id,v.product_id),'404'::jsonb);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.offer_product_rating(target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.offer_product_rating(target bigint) TO scope_runtime;
