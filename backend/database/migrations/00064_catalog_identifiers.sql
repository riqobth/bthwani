-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION catalog.discovery_barcode_offers(code text, after_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(offer ORDER BY (offer->>'id')::bigint),'[]'::jsonb)
 FROM (
   SELECT entry.offer
   FROM (
     SELECT DISTINCT g.store_id
     FROM catalog.effective_sku_gtins g
     JOIN merchants.discoverable_stores store ON store.id=g.store_id
     WHERE g.gtin=code AND catalog.valid_gtin(code)
   ) matched
   CROSS JOIN LATERAL jsonb_array_elements(catalog.public_gtin_catalogue(matched.store_id,code)) entry(offer)
   WHERE (entry.offer->>'id')::bigint>after_id
   ORDER BY (entry.offer->>'id')::bigint LIMIT 24
 ) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.discovery_barcode_offers(code text, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.discovery_barcode_offers(code text, after_id bigint) TO scope_runtime;


-- +goose StatementBegin
CREATE FUNCTION catalog.owner_gtin(subject uuid, target_store bigint, target_item bigint) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(g.gtin,'') FROM catalog.owner_items o
 JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
 LEFT JOIN catalog.effective_sku_gtins g ON g.sku_id=i.sku_id
 WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_item;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.owner_gtin(subject uuid, target_store bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.owner_gtin(subject uuid, target_store bigint, target_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.owner_gtin_items(subject uuid, target_store bigint, code text) RETURNS TABLE(item_id bigint)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT o.id FROM catalog.owner_items o JOIN catalog.store_items i ON i.id=o.id
 JOIN catalog.effective_sku_gtins g ON g.sku_id=i.sku_id AND g.store_id=o.store_id
 WHERE o.provider_subject=subject AND o.store_id=target_store AND g.gtin=code ORDER BY o.id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.owner_gtin_items(subject uuid, target_store bigint, code text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.owner_gtin_items(subject uuid, target_store bigint, code text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_gtin_catalogue(target bigint, code text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(p.offer ORDER BY p.id),'[]'::jsonb)
 FROM catalog.public_store_items p
 JOIN catalog.store_items i ON i.id=p.id AND i.store_id=p.store_id
 WHERE p.store_id=target AND catalog.valid_gtin(code) AND EXISTS(
  SELECT FROM catalog.effective_sku_gtins g
  WHERE g.sku_id=i.sku_id AND g.store_id=i.store_id AND g.gtin=code);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_gtin_catalogue(target bigint, code text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_gtin_catalogue(target bigint, code text) TO scope_runtime;
