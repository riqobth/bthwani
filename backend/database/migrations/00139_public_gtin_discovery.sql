-- +goose Up
-- Exact barcode reads share the public catalogue's publication and stock rules.
-- +goose StatementBegin
CREATE FUNCTION catalog.public_gtin_catalogue(target bigint, code text, include_pickup boolean)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT coalesce(jsonb_agg(
        jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,'unit',i.unit,
            'priceMinor',i.price_minor,'currency',i.currency,
            'stockQty',CASE WHEN include_pickup THEN greatest(s.available_qty,b.max_qty) ELSE s.available_qty END)
        || CASE WHEN include_pickup THEN jsonb_build_object('centralStockQty',s.available_qty,
            'pickupStock',coalesce(b.balances,'[]'::jsonb)) ELSE '{}'::jsonb END
        ORDER BY i.id), '[]'::jsonb)
    FROM catalog.sku_gtins g
    JOIN catalog.store_skus k ON k.id=g.sku_id AND k.store_id=g.store_id
    JOIN catalog.store_items i ON i.sku_id=k.id AND i.store_id=k.store_id AND i.available
    JOIN merchants.direct_stores store ON store.id=i.store_id
    JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
    JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
    JOIN inventory.stock s ON s.id=i.stock_id
    CROSS JOIN LATERAL (
        SELECT max(located.available_qty) AS max_qty,
            jsonb_agg(jsonb_build_object('branchId',located.branch_id,'stockQty',located.available_qty)
                      ORDER BY located.branch_id) AS balances
        FROM inventory.stock located
        JOIN merchants.available_pickup_branches pub ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
        WHERE include_pickup AND store.pickup_enabled AND located.parent_stock_id=s.id AND located.available_qty>0
    ) b
    WHERE g.store_id=target AND g.gtin=code AND catalog.valid_gtin(code)
      AND (CASE WHEN include_pickup THEN greatest(s.available_qty,b.max_qty) ELSE s.available_qty END)>0;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_gtin_catalogue(bigint,text,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.public_gtin_catalogue(bigint,text,boolean) TO scope_runtime;

-- The same Store route serves direct links and marketplace discovery.
-- Keep the ordinary pickup catalogue available for direct-only publications.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_catalogue_with_pickup(target bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT coalesce(jsonb_agg(jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,
        'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,
        'stockQty',greatest(s.available_qty,b.max_qty),'centralStockQty',s.available_qty,
        'pickupStock',coalesce(b.balances,'[]'::jsonb)) ORDER BY i.id),'[]'::jsonb)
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
    WHERE store.id=target AND greatest(s.available_qty,b.max_qty)>0;
$$;
-- +goose StatementEnd

-- +goose Down
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_catalogue_with_pickup(target bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT coalesce(jsonb_agg(jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,
        'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,
        'stockQty',greatest(s.available_qty,b.max_qty),'centralStockQty',s.available_qty,
        'pickupStock',coalesce(b.balances,'[]'::jsonb)) ORDER BY i.id),'[]'::jsonb)
    FROM merchants.published_stores store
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
    WHERE store.id=target AND greatest(s.available_qty,b.max_qty)>0;
$$;
-- +goose StatementEnd
DROP FUNCTION catalog.public_gtin_catalogue(bigint,text,boolean);
