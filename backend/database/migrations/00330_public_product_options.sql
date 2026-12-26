-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION catalog.public_related_catalogue(target bigint, anchor_id bigint, after_id bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 WITH anchor AS MATERIALIZED (
   SELECT i.id, sv.product_id
   FROM merchants.direct_stores store
   JOIN catalog.store_items i ON i.store_id=store.id AND i.id=anchor_id AND i.available
   JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
   JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
   JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
   LEFT JOIN catalog.shared_variants sv ON sv.id=p.shared_variant_id
   WHERE store.id=target AND jsonb_array_length(catalog.public_catalogue_selection(target,0,ARRAY[i.id]))=1
 ), candidates AS (
   SELECT i.id
   FROM anchor a
   JOIN catalog.store_items i ON i.store_id=target AND i.available AND i.id>after_id
   JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
   JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
   JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
   LEFT JOIN catalog.shared_variants sv ON sv.id=p.shared_variant_id
   WHERE i.id<>a.id AND a.product_id IS NOT NULL AND sv.product_id=a.product_id
     AND jsonb_array_length(catalog.public_catalogue_selection(target,0,ARRAY[i.id]))=1
   ORDER BY i.id LIMIT CASE WHEN after_id=0 THEN 23 ELSE 24 END
 ), selected AS MATERIALIZED (
 SELECT CASE WHEN EXISTS(SELECT FROM anchor)
   THEN catalog.public_catalogue_selection(target,after_id,
     coalesce((SELECT array_agg(id ORDER BY id) FROM candidates),ARRAY[]::bigint[]) ||
     CASE WHEN after_id=0 THEN ARRAY[(SELECT id FROM anchor)] ELSE ARRAY[]::bigint[] END)
   ELSE NULL END AS payload
 )
 SELECT CASE WHEN payload IS NULL THEN NULL ELSE coalesce((
  SELECT jsonb_agg(entry.offer || jsonb_strip_nulls(jsonb_build_object('productTitle',sp.title,'optionLabel',sv.label))
                   ORDER BY (entry.offer->>'id')::bigint)
  FROM jsonb_array_elements(payload) entry(offer)
  JOIN catalog.store_items i ON i.id=(entry.offer->>'id')::bigint AND i.store_id=target
  JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
  JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
  JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
  LEFT JOIN catalog.shared_variants sv ON sv.id=p.shared_variant_id
  LEFT JOIN catalog.shared_products sp ON sp.id=sv.product_id
 ),'[]'::jsonb) END FROM selected;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_related_catalogue(bigint,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.public_related_catalogue(bigint,bigint,bigint) TO scope_runtime;

-- Only advertise options when another saleable offer shares the explicit
-- product identity in this Store. The public projection owns eligibility.
-- +goose StatementBegin
CREATE FUNCTION catalog.public_offer_option_ids(target bigint, wanted bigint[])
RETURNS bigint[] LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce(array_agg(i.id ORDER BY i.id),ARRAY[]::bigint[])
 FROM catalog.store_items i
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
 JOIN catalog.shared_variants sv ON sv.id=p.shared_variant_id
 WHERE i.store_id=target AND i.id=ANY(wanted)
   AND jsonb_array_length(catalog.public_catalogue_selection(target,0,ARRAY[i.id]))=1
   AND EXISTS (
    SELECT FROM catalog.shared_variants sibling
    JOIN catalog.products sp ON sp.shared_variant_id=sibling.id AND sp.store_id=target
    JOIN catalog.variants v2 ON v2.product_id=sp.id AND v2.store_id=sp.store_id
    JOIN catalog.store_skus k2 ON k2.variant_id=v2.id AND k2.store_id=v2.store_id
    JOIN catalog.store_items i2 ON i2.sku_id=k2.id AND i2.store_id=k2.store_id
    WHERE sibling.product_id=sv.product_id AND i2.id<>i.id
      AND jsonb_array_length(catalog.public_catalogue_selection(target,0,ARRAY[i2.id]))=1
   );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_offer_option_ids(bigint,bigint[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.public_offer_option_ids(bigint,bigint[]) TO scope_runtime;

-- +goose Down
DROP FUNCTION catalog.public_offer_option_ids(bigint,bigint[]);
DROP FUNCTION catalog.public_related_catalogue(bigint,bigint,bigint);
