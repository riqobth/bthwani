-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION catalog.public_catalogue_page(target bigint, after_id bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT coalesce(jsonb_agg(page.item ORDER BY page.id),'[]'::jsonb)
    FROM (
      SELECT i.id,jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,
        'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,
        'stockQty',greatest(s.available_qty,b.max_qty),'centralStockQty',s.available_qty,
        'pickupStock',coalesce(b.balances,'[]'::jsonb)) AS item
      FROM merchants.direct_stores store
      JOIN catalog.store_items i ON i.store_id=store.id AND i.available
      JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
      JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
      JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
      JOIN inventory.stock s ON s.id=i.stock_id
      CROSS JOIN LATERAL (
        SELECT max(located.available_qty) AS max_qty,
          jsonb_agg(jsonb_build_object('branchId',located.branch_id,'stockQty',located.available_qty)
                    ORDER BY located.branch_id) AS balances
        FROM inventory.stock located
        JOIN merchants.available_pickup_branches pub ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
        WHERE store.pickup_enabled AND located.parent_stock_id=s.id AND located.available_qty>0
      ) b
      WHERE store.id=target AND i.id>after_id AND greatest(s.available_qty,b.max_qty)>0
      ORDER BY i.id LIMIT 24
    ) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_catalogue_page(bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.public_catalogue_page(bigint,bigint) TO scope_runtime;
-- +goose Down
DROP FUNCTION catalog.public_catalogue_page(bigint,bigint);
