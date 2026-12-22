-- +goose Up
-- Only recorded pack identities support comparable prices.
-- +goose StatementBegin
CREATE FUNCTION catalog.fixed_pack_comparison(stock uuid,price bigint) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('kind',kind,'priceMinor',(price::numeric*1000/base_amount)::bigint)
 FROM inventory.fixed_sale_packs WHERE stock_id=stock
 AND mod(price::numeric*1000,base_amount)=0
 AND price::numeric*1000/base_amount BETWEEN 0 AND 9007199254740991;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.fixed_pack_comparison(uuid,bigint) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_gtin_catalogue(target bigint, code text, include_pickup boolean)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT coalesce(jsonb_agg(
        jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,'unit',i.unit,
            'priceMinor',i.price_minor,'currency',i.currency,
            'stockQty',CASE WHEN include_pickup THEN greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty) ELSE inventory.saleable_lot_qty(s.id,s.available_qty) END) || jsonb_strip_nulls(jsonb_build_object('category',catalog.public_offer_category(p.shared_variant_id),
            'comparisonPrice',catalog.fixed_pack_comparison(i.stock_id,i.price_minor)))
        || CASE WHEN include_pickup THEN jsonb_build_object('centralStockQty',inventory.saleable_lot_qty(s.id,s.available_qty),
            'pickupStock',coalesce(b.balances,'[]'::jsonb)) ELSE '{}'::jsonb END
        ORDER BY i.id), '[]'::jsonb)
    FROM catalog.effective_sku_gtins g
    JOIN catalog.store_skus k ON k.id=g.sku_id AND k.store_id=g.store_id
    JOIN catalog.store_items i ON i.sku_id=k.id AND i.store_id=k.store_id AND i.available
    JOIN merchants.direct_stores store ON store.id=i.store_id
    JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
    JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
    JOIN inventory.stock s ON s.id=i.stock_id
    CROSS JOIN LATERAL (
        SELECT max(inventory.saleable_lot_qty(located.id,located.available_qty)) AS max_qty,
            jsonb_agg(jsonb_build_object('branchId',located.branch_id,'stockQty',inventory.saleable_lot_qty(located.id,located.available_qty))
                      ORDER BY located.branch_id) AS balances
        FROM inventory.stock located
        JOIN merchants.available_pickup_branches pub ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
        WHERE include_pickup AND store.pickup_enabled AND located.parent_stock_id=s.id AND inventory.saleable_lot_qty(located.id,located.available_qty)>0
    ) b
    WHERE g.store_id=target AND g.gtin=code AND catalog.valid_gtin(code)
      AND (CASE WHEN include_pickup THEN greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty) ELSE inventory.saleable_lot_qty(s.id,s.available_qty) END)>0;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_catalogue_with_pickup(target bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT coalesce(jsonb_agg(jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,
        'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,
        'stockQty',greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty),'centralStockQty',inventory.saleable_lot_qty(s.id,s.available_qty),
        'pickupStock',coalesce(b.balances,'[]'::jsonb)) || jsonb_strip_nulls(jsonb_build_object('category',catalog.public_offer_category(p.shared_variant_id),
            'comparisonPrice',catalog.fixed_pack_comparison(i.stock_id,i.price_minor))) ORDER BY i.id),'[]'::jsonb)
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
    WHERE store.id=target AND greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty)>0;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_catalogue_page(target bigint, after_id bigint)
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
      WHERE store.id=target AND i.id>after_id AND greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty)>0
      ORDER BY i.id LIMIT 24
    ) page;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_central_catalogue(target bigint) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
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
-- +goose Down
-- Preserve public price projections through forward recovery.
