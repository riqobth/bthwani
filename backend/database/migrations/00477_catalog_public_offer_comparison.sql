-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION catalog.public_offer_comparison(target_store bigint,target bigint) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE offer jsonb; attrs jsonb; measured jsonb;
BEGIN
 SELECT i.offer INTO offer FROM catalog.public_store_items i WHERE i.store_id=target_store AND i.id=target;
 IF offer IS NULL THEN
  measured:=catalog.public_variable_offer(target_store,target);
  IF measured IS NULL THEN RETURN '404'::jsonb; END IF;
 END IF;
 SELECT v.attributes INTO attrs FROM catalog.store_items i
  JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
  LEFT JOIN catalog.variants v ON v.id=k.variant_id
 WHERE i.store_id=target_store AND i.id=target;
 IF measured IS NOT NULL THEN
  RETURN jsonb_build_object('storeId',target_store,'itemId',target,'title',measured->>'title',
   'unit',measured->>'baseUnit','priceMinor',measured->'rateMinor','currency',measured->>'currency',
   'measurement',measured->>'kind','attributes',coalesce(attrs,'{}'::jsonb));
 END IF;
 RETURN jsonb_build_object('storeId',target_store,'itemId',target,'title',offer->>'title',
  'unit',offer->>'unit','priceMinor',offer->'priceMinor','currency',offer->>'currency',
  'attributes',coalesce(attrs,'{}'::jsonb));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_offer_comparison(target_store bigint,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_offer_comparison(target_store bigint,target bigint) TO scope_runtime;
