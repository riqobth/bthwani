-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION catalog.operator_legacy_catalogue(subject uuid, after_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 IF after_id IS NULL OR after_id<0 THEN RETURN '400'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('itemId',x.id,'storeId',x.store_id,'storeName',x.name,
  'title',x.title,'gtin',coalesce(x.gtin,''),'revision',x.revision::text) ORDER BY x.id),'[]'::jsonb) INTO result
 FROM (
  SELECT i.id,i.store_id,st.name,p.title,g.gtin,i.revision FROM catalog.store_items i
  JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
  JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
  JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
  JOIN merchants.stores st ON st.id=i.store_id
  LEFT JOIN catalog.sku_gtins g ON g.sku_id=k.id
  WHERE p.shared_variant_id IS NULL AND i.id>after_id ORDER BY i.id LIMIT 50
 ) x;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.operator_legacy_catalogue(subject uuid, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.operator_legacy_catalogue(subject uuid, after_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_offer_option_ids(target bigint, wanted bigint[]) RETURNS bigint[]
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION catalog.public_offer_option_ids(target bigint, wanted bigint[]) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_offer_option_ids(target bigint, wanted bigint[]) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.shared_catalogue_page(subject uuid, target_store bigint, term text, after_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF (target_store IS NULL AND NOT catalog.shared_operator(subject)) OR
    (target_store IS NOT NULL AND NOT catalog.shared_store_access(subject,target_store)) THEN RETURN NULL; END IF;
 IF term IS NULL OR char_length(term)>120 OR after_id IS NULL OR after_id<0 THEN RETURN NULL; END IF;
 SELECT coalesce(jsonb_agg(catalog.shared_variant_json(x.id) ORDER BY x.id),'[]'::jsonb) INTO result
 FROM (SELECT v.id FROM catalog.shared_variants v JOIN catalog.shared_products p ON p.id=v.product_id
 WHERE (p.scope_store_id IS NULL OR p.scope_store_id=target_store) AND v.id>after_id
 AND (term='' OR strpos(lower(p.title||' '||p.brand||' '||v.label),lower(term))>0 OR v.gtin=term)
 ORDER BY v.id LIMIT 50) x;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.shared_catalogue_page(subject uuid, target_store bigint, term text, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.shared_catalogue_page(subject uuid, target_store bigint, term text, after_id bigint) TO scope_runtime;
