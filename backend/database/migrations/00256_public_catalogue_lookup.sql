-- +goose Up
-- Share the public, published, saleable offer projection between pagination
-- and bounded identity lookup. Neither path exposes private inventory rows.
-- +goose StatementBegin
CREATE FUNCTION catalog.public_catalogue_selection(target bigint, after_id bigint, wanted bigint[])
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT coalesce(jsonb_agg(page.item ORDER BY page.id),'[]'::jsonb)
    FROM (
      SELECT i.id,jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,
        'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,
        'stockQty',greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty),'centralStockQty',inventory.saleable_lot_qty(s.id,s.available_qty),
        'pickupStock',coalesce(b.balances,'[]'::jsonb)) || jsonb_strip_nulls(jsonb_build_object('category',catalog.public_offer_category(p.shared_variant_id),
            'comparisonPrice',catalog.fixed_pack_comparison(i.stock_id,i.price_minor))) AS item
      FROM merchants.direct_stores store
      JOIN catalog.store_items i ON i.store_id=store.id AND i.available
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
REVOKE ALL ON FUNCTION catalog.public_catalogue_selection(bigint,bigint,bigint[]) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_catalogue_page(target bigint, after_id bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT catalog.public_catalogue_selection(target,after_id,NULL);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.public_catalogue_lookup(target bigint, wanted bigint[])
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF wanted IS NULL OR cardinality(wanted) NOT BETWEEN 1 AND 50 OR
    EXISTS(SELECT FROM unnest(wanted) id WHERE id IS NULL OR id<1 OR id>9007199254740991) OR
    (SELECT count(DISTINCT id) FROM unnest(wanted) id)<>cardinality(wanted)
 THEN RAISE EXCEPTION 'invalid offer identities' USING ERRCODE='22023'; END IF;
 RETURN catalog.public_catalogue_selection(target,0,wanted);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_catalogue_lookup(bigint,bigint[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.public_catalogue_lookup(bigint,bigint[]) TO scope_runtime;
-- +goose Down
-- Preserve public read contracts during forward recovery.
