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
    SELECT coalesce(jsonb_agg(page.item ORDER BY page.id),'[]'::jsonb)
    FROM (
      SELECT i.id,jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,
        'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,
        'stockQty',greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty),'centralStockQty',inventory.saleable_lot_qty(s.id,s.available_qty),
        'pickupStock',coalesce(b.balances,'[]'::jsonb)) || jsonb_strip_nulls(jsonb_build_object('category',catalog.public_offer_category(p.shared_variant_id),
            'comparisonPrice',catalog.fixed_pack_comparison(i.stock_id,i.price_minor))) AS item
      FROM merchants.published_stores store
      JOIN catalog.store_items i ON i.store_id=store.id AND i.available AND NOT EXISTS (SELECT FROM inventory.variable_sale_units measured WHERE measured.stock_id=i.stock_id)
      JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
      JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
      JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
      JOIN inventory.stock s ON s.id=i.stock_id
      CROSS JOIN LATERAL (
        SELECT max(inventory.saleable_lot_qty(located.id,located.available_qty)) AS max_qty,
          jsonb_agg(jsonb_build_object('branchId',located.branch_id,'stockQty',inventory.saleable_lot_qty(located.id,located.available_qty))
                    ORDER BY located.branch_id) AS balances
        FROM inventory.stock located
        JOIN merchants.available_pickup_branches pub ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
        WHERE store.pickup_enabled AND located.parent_stock_id=s.id AND inventory.saleable_lot_qty(located.id,located.available_qty)>0
      ) b
      WHERE store.id=target AND i.id>after_id AND (wanted IS NULL OR i.id=ANY(wanted)) AND greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty)>0
      ORDER BY i.id LIMIT CASE WHEN wanted IS NULL THEN 24 ELSE 50 END
    ) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_catalogue_selection(target bigint, after_id bigint, wanted bigint[]) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_catalogue_with_pickup(target bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,
        'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,
        'stockQty',greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty),'centralStockQty',inventory.saleable_lot_qty(s.id,s.available_qty),
        'pickupStock',coalesce(b.balances,'[]'::jsonb)) || jsonb_strip_nulls(jsonb_build_object('category',catalog.public_offer_category(p.shared_variant_id),
            'comparisonPrice',catalog.fixed_pack_comparison(i.stock_id,i.price_minor))) ORDER BY i.id),'[]'::jsonb)
    FROM merchants.published_stores store
    JOIN catalog.store_items i ON i.store_id=store.id AND i.available AND NOT EXISTS (SELECT FROM inventory.variable_sale_units measured WHERE measured.stock_id=i.stock_id)
    JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
    JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
    JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
    JOIN inventory.stock s ON s.id=i.stock_id
    CROSS JOIN LATERAL (
      SELECT max(inventory.saleable_lot_qty(located.id,located.available_qty)) AS max_qty,
        jsonb_agg(jsonb_build_object('branchId',located.branch_id,'stockQty',inventory.saleable_lot_qty(located.id,located.available_qty))
                  ORDER BY located.branch_id) AS balances
      FROM inventory.stock located
      JOIN merchants.available_pickup_branches pub ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
      WHERE store.pickup_enabled AND located.parent_stock_id=s.id AND inventory.saleable_lot_qty(located.id,located.available_qty)>0
    ) b
    WHERE store.id=target AND greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty)>0;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_catalogue_with_pickup(target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_catalogue_with_pickup(target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_central_catalogue(target bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',i.id,'storeId',i.store_id,
  'title',i.title,'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,'stockQty',i.stock_qty)
  || jsonb_strip_nulls(jsonb_build_object('category',catalog.public_offer_category(p.shared_variant_id),
            'comparisonPrice',catalog.fixed_pack_comparison(item.stock_id,i.price_minor)))
  ORDER BY i.id),'[]'::jsonb)
 FROM catalog.public_store_items i
 JOIN catalog.store_items item ON item.id=i.id AND item.store_id=i.store_id
 JOIN catalog.store_skus k ON k.id=item.sku_id AND k.store_id=item.store_id
 JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
 WHERE i.store_id=target;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_central_catalogue(target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_central_catalogue(target bigint) TO scope_runtime;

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
