-- +goose Up
DROP FUNCTION catalog.public_variable_offers(bigint,bigint,text);

-- +goose StatementBegin
CREATE FUNCTION catalog.public_variable_offers(target_store bigint, after_id bigint, code text, query text) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce(jsonb_agg(page.offer ORDER BY page.id),'[]'::jsonb)
 FROM (
  SELECT i.id,catalog.public_variable_offer(target_store,i.id) AS offer
  FROM catalog.store_items i
  JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
  JOIN catalog.variant_details p ON p.id=k.variant_id
  LEFT JOIN LATERAL catalog.public_offer_search_query(query) q ON true
  CROSS JOIN LATERAL (SELECT CASE WHEN q.needle ~ '^([0-9]{8}|[0-9]{12}|[0-9]{13}|[0-9]{14})$'
   AND catalog.valid_gtin(lpad(q.needle,14,'0')) THEN lpad(q.needle,14,'0') END AS gtin) barcode
  WHERE i.store_id=target_store AND i.id>after_id
   AND (code IS NULL OR (catalog.valid_gtin(code) AND EXISTS(
    SELECT FROM catalog.effective_sku_gtins g WHERE g.store_id=i.store_id AND g.sku_id=i.sku_id AND g.gtin=code)))
   AND (query IS NULL OR (barcode.gtin IS NOT NULL AND EXISTS(
    SELECT FROM catalog.effective_sku_gtins g WHERE g.store_id=i.store_id AND g.sku_id=i.sku_id AND g.gtin=barcode.gtin)) OR greatest(
    catalog.offer_search_score(i.id,p.title,inventory.measured_base_unit(v.kind),catalog.public_offer_category(p.id),q.needle,q.terms),
    catalog.offer_search_score(i.id,catalog.search_product_title(i.id,p.title),inventory.measured_base_unit(v.kind),catalog.public_offer_category(p.id),q.needle,q.terms)
   ) IS NOT NULL)
   AND catalog.public_variable_offer(target_store,i.id) IS NOT NULL
  ORDER BY i.id LIMIT 24
 ) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_variable_offers(target_store bigint, after_id bigint, code text, query text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_variable_offers(target_store bigint, after_id bigint, code text, query text) TO scope_runtime;
