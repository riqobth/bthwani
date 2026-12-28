-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_catalogue_lookup(target bigint, wanted bigint[]) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF wanted IS NULL OR cardinality(wanted) NOT BETWEEN 1 AND 50 OR
    EXISTS(SELECT FROM unnest(wanted) id WHERE id IS NULL OR id<1 OR id>9007199254740991) OR
    (SELECT count(DISTINCT id) FROM unnest(wanted) id)<>cardinality(wanted)
 THEN RAISE EXCEPTION 'invalid offer identities' USING ERRCODE='22023'; END IF;
 RETURN catalog.public_catalogue_selection(target,0,wanted);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_catalogue_lookup(target bigint, wanted bigint[]) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_catalogue_lookup(target bigint, wanted bigint[]) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_catalogue_page(target bigint, after_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT catalog.public_catalogue_selection(target,after_id,NULL);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_catalogue_page(target bigint, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_catalogue_page(target bigint, after_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_catalogue_selection(target bigint, after_id bigint, wanted bigint[]) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(page.offer ORDER BY page.id),'[]'::jsonb)
 FROM (
  SELECT i.id,i.offer FROM catalog.public_store_items i
  WHERE i.store_id=target AND i.id>after_id AND (wanted IS NULL OR i.id=ANY(wanted))
  ORDER BY i.id LIMIT CASE WHEN wanted IS NULL THEN 24 ELSE 50 END
 ) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_catalogue_selection(target bigint, after_id bigint, wanted bigint[]) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_catalogue(target bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(i.offer ORDER BY i.id),'[]'::jsonb)
 FROM catalog.public_store_items i WHERE i.store_id=target;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_catalogue(target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_catalogue(target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_related_catalogue(target bigint, anchor_id bigint, after_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 WITH anchor AS MATERIALIZED (
   SELECT i.id, sv.product_id
   FROM merchants.published_stores store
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
REVOKE ALL ON FUNCTION catalog.public_related_catalogue(target bigint, anchor_id bigint, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_related_catalogue(target bigint, anchor_id bigint, after_id bigint) TO scope_runtime;
