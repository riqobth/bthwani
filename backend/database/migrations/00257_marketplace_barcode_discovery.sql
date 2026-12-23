-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION catalog.marketplace_barcode_offers(code text, after_id bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce(jsonb_agg(offer ORDER BY (offer->>'id')::bigint),'[]'::jsonb)
 FROM (
   SELECT entry.offer
   FROM (
     SELECT DISTINCT g.store_id
     FROM catalog.effective_sku_gtins g
     JOIN merchants.published_stores store ON store.id=g.store_id
     WHERE g.gtin=code AND catalog.valid_gtin(code)
   ) matched
   CROSS JOIN LATERAL jsonb_array_elements(catalog.public_gtin_catalogue(matched.store_id,code,true)) entry(offer)
   WHERE (entry.offer->>'id')::bigint>after_id
   ORDER BY (entry.offer->>'id')::bigint LIMIT 24
 ) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.marketplace_barcode_offers(text,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.marketplace_barcode_offers(text,bigint) TO scope_runtime;
-- +goose Down
DROP FUNCTION catalog.marketplace_barcode_offers(text,bigint);
