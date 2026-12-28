-- +goose Up
CREATE VIEW catalog.discovery_offers AS
 SELECT i.id,i.store_id,i.title,i.unit,i.offer->'category' AS category,i.offer
 FROM catalog.public_store_items i
 JOIN merchants.discoverable_stores store ON store.id=i.store_id
 UNION ALL
 SELECT i.id,i.store_id,p.title,i.unit,catalog.public_offer_category(p.shared_variant_id),published.offer
 FROM merchants.discoverable_stores store
 JOIN catalog.store_items i ON i.store_id=store.id AND i.available
 JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variants variant ON variant.id=k.variant_id AND variant.store_id=k.store_id
 JOIN catalog.effective_products p ON p.id=variant.product_id AND p.store_id=variant.store_id
 CROSS JOIN LATERAL (SELECT catalog.public_variable_offer(i.store_id,i.id) AS offer OFFSET 0) published
 WHERE published.offer IS NOT NULL;

DROP FUNCTION catalog.discovery_search_offers(text, bigint);
-- +goose StatementBegin
CREATE FUNCTION catalog.discovery_search_offers(query text, page_offset bigint) RETURNS jsonb
 LANGUAGE sql STABLE STRICT SECURITY DEFINER
 SET search_path TO 'pg_catalog'
 AS $$
 SELECT coalesce(jsonb_agg(page.offer ORDER BY page.rank DESC,page.id),'[]'::jsonb)
 FROM (
  SELECT i.offer,score.rank,i.id
  FROM catalog.public_offer_search_query(query) q
  CROSS JOIN catalog.discovery_offers i
  CROSS JOIN LATERAL catalog.offer_search_score(i.id,i.title,i.unit,i.category,q.needle,q.terms) score(rank)
  WHERE q.needle<>'' AND score.rank IS NOT NULL
  ORDER BY score.rank DESC,i.id LIMIT 24 OFFSET page_offset
 ) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.discovery_search_offers(query text, page_offset bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.discovery_search_offers(query text, page_offset bigint) TO scope_runtime;

DROP FUNCTION catalog.discovery_category_offers(bigint, bigint);
-- +goose StatementBegin
CREATE FUNCTION catalog.discovery_category_offers(category bigint, page_offset bigint) RETURNS jsonb
 LANGUAGE sql STABLE STRICT SECURITY DEFINER
 SET search_path TO 'pg_catalog'
 AS $$
 WITH RECURSIVE subtree AS (
  SELECT id FROM catalog.product_categories WHERE id=category AND active
  UNION ALL SELECT c.id FROM catalog.product_categories c JOIN subtree t ON c.parent_id=t.id WHERE c.active
 )
 SELECT coalesce(jsonb_agg(page.offer ORDER BY page.id),'[]'::jsonb)
 FROM (
  SELECT i.id,i.offer FROM catalog.discovery_offers i
  JOIN subtree t ON t.id=(i.category->>'id')::bigint
  WHERE page_offset BETWEEN 0 AND 1000
  ORDER BY i.id LIMIT 24 OFFSET greatest(0,least(page_offset,1000))
 ) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.discovery_category_offers(category bigint, page_offset bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.discovery_category_offers(category bigint, page_offset bigint) TO scope_runtime;
