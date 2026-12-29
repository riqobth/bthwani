-- +goose Up
ALTER TABLE catalog.store_items ADD COLUMN complementary_items bigint[] NOT NULL DEFAULT ARRAY[]::bigint[]
 CHECK (cardinality(complementary_items)<=6);

-- +goose StatementBegin
CREATE FUNCTION catalog.owner_offer_complements(subject uuid, target_store bigint, target bigint, after_id bigint) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('storeId',i.store_id,'itemId',i.id,'revision',i.revision::text,
  'selected',coalesce((SELECT jsonb_agg(jsonb_build_object('id',x.id,'productId',v.product_id,'title',d.title) ORDER BY n.ord)
   FROM unnest(i.complementary_items) WITH ORDINALITY n(id,ord)
   JOIN catalog.store_items x ON x.id=n.id AND x.store_id=i.store_id
   JOIN catalog.store_skus k ON k.id=x.sku_id AND k.store_id=x.store_id
   JOIN catalog.variants v ON v.id=k.variant_id JOIN catalog.variant_details d ON d.id=v.id),'[]'::jsonb),
  'candidates',coalesce((SELECT jsonb_agg(jsonb_build_object('id',x.id,'productId',v.product_id,'title',d.title) ORDER BY x.id)
   FROM (SELECT id,sku_id,store_id FROM catalog.store_items WHERE store_id=target_store AND available
    AND id>after_id AND id<>target AND NOT EXISTS(
     SELECT FROM catalog.store_skus ak JOIN catalog.variants av ON av.id=ak.variant_id
     JOIN catalog.store_items anchor ON anchor.sku_id=ak.id AND anchor.store_id=ak.store_id
     JOIN catalog.store_skus ck ON ck.id=catalog.store_items.sku_id AND ck.store_id=target_store
     JOIN catalog.variants cv ON cv.id=ck.variant_id
     WHERE anchor.id=target AND av.product_id=cv.product_id)
    ORDER BY id LIMIT 50) x
   JOIN catalog.store_skus k ON k.id=x.sku_id AND k.store_id=x.store_id
   JOIN catalog.variants v ON v.id=k.variant_id JOIN catalog.variant_details d ON d.id=v.id),'[]'::jsonb))
 FROM catalog.owner_items_all o JOIN catalog.store_items i ON i.id=o.id
 WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target AND after_id BETWEEN 0 AND 9007199254740991;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.owner_offer_complements(subject uuid, target_store bigint, target bigint, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.owner_offer_complements(subject uuid, target_store bigint, target bigint, after_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.set_offer_complements(subject uuid,target_store bigint,target bigint,expected bigint,choices bigint[]) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE item catalog.store_items%ROWTYPE; anchor_product bigint; products bigint[];
BEGIN
 IF expected IS NULL OR expected<1 OR choices IS NULL OR cardinality(choices)>6
  OR EXISTS(SELECT FROM unnest(choices) c WHERE c IS NULL OR c<1 OR c>9007199254740991)
  OR (SELECT count(DISTINCT c) FROM unnest(choices) c)<>cardinality(choices) THEN RETURN -2; END IF;
 IF NOT catalog.bundle_owner(subject,target_store) THEN RETURN 0; END IF;
 SELECT i.* INTO item FROM catalog.store_items i WHERE i.store_id=target_store AND i.id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN 0; END IF;
 IF item.revision<>expected THEN
  IF item.revision-1=expected AND item.complementary_items=choices THEN RETURN item.revision; END IF;
  RETURN -1;
 END IF;
 SELECT v.product_id INTO anchor_product FROM catalog.store_skus k JOIN catalog.variants v ON v.id=k.variant_id
 WHERE k.id=item.sku_id AND k.store_id=target_store;
 SELECT array_agg(v.product_id) INTO products FROM catalog.store_items x
 JOIN catalog.store_skus k ON k.id=x.sku_id AND k.store_id=x.store_id
 JOIN catalog.variants v ON v.id=k.variant_id
 WHERE x.store_id=target_store AND x.available AND x.id=ANY(choices);
 IF coalesce(cardinality(products),0)<>cardinality(choices) OR anchor_product=ANY(products)
  OR (SELECT count(DISTINCT p) FROM unnest(products) p)<>cardinality(choices) THEN RETURN -2; END IF;
 IF item.complementary_items=choices THEN RETURN item.revision; END IF;
 IF item.revision=9223372036854775807 THEN RETURN -1; END IF;
 UPDATE catalog.store_items SET complementary_items=choices,revision=revision+1 WHERE id=target;
 RETURN expected+1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.set_offer_complements(subject uuid,target_store bigint,target bigint,expected bigint,choices bigint[]) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.set_offer_complements(subject uuid,target_store bigint,target bigint,expected bigint,choices bigint[]) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_offer_complements(target_store bigint,target bigint) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 WITH anchor AS MATERIALIZED (
  SELECT i.id,i.complementary_items,v.product_id,p.category_id,c.parent_id
  FROM catalog.store_items i JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
  JOIN catalog.variants v ON v.id=k.variant_id JOIN catalog.products p ON p.id=v.product_id
  LEFT JOIN catalog.product_categories c ON c.id=p.category_id AND c.active
  WHERE i.store_id=target_store AND i.id=target AND
   (EXISTS(SELECT FROM catalog.public_store_items f WHERE f.id=i.id AND f.store_id=target_store)
    OR catalog.public_variable_offer(target_store,i.id) IS NOT NULL)
 ), candidates AS MATERIALIZED (
  SELECT DISTINCT ON (v.product_id) i.id,v.product_id,
   CASE WHEN i.id=ANY(a.complementary_items) THEN array_position(a.complementary_items,i.id)
    WHEN p.category_id=a.category_id THEN 7 ELSE 8 END AS priority
  FROM anchor a JOIN catalog.store_items i ON i.store_id=target_store AND i.available
  JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
  JOIN catalog.variants v ON v.id=k.variant_id JOIN catalog.products p ON p.id=v.product_id
  LEFT JOIN catalog.product_categories c ON c.id=p.category_id AND c.active
  WHERE v.product_id<>a.product_id AND
   (i.id=ANY(a.complementary_items) OR (cardinality(a.complementary_items)=0 AND
    (p.category_id=a.category_id OR (a.parent_id IS NOT NULL AND c.parent_id=a.parent_id))))
   AND (EXISTS(SELECT FROM catalog.public_store_items f WHERE f.id=i.id AND f.store_id=target_store)
    OR catalog.public_variable_offer(target_store,i.id) IS NOT NULL)
  ORDER BY v.product_id,priority,i.id
 ), chosen AS MATERIALIZED (SELECT * FROM candidates ORDER BY priority,id LIMIT 6),
 entries AS (
  SELECT x.id,x.priority,CASE WHEN f.id IS NOT NULL THEN jsonb_build_object('kind','fixed','offer',f.offer)
   ELSE jsonb_build_object('kind','measured','offer',catalog.public_variable_offer(target_store,x.id)) END AS entry
  FROM chosen x LEFT JOIN catalog.public_store_items f ON f.id=x.id AND f.store_id=target_store
 )
 SELECT CASE WHEN NOT EXISTS(SELECT FROM anchor) THEN NULL
  ELSE coalesce((SELECT jsonb_agg(entry ORDER BY priority,id) FROM entries),'[]'::jsonb) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_offer_complements(target_store bigint,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_offer_complements(target_store bigint,target bigint) TO scope_runtime;
