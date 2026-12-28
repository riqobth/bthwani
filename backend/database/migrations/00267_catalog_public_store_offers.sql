-- +goose Up
-- One public offer projection serves Store pages, discovery, favorites and checkout review.
CREATE VIEW catalog.public_store_items AS
 SELECT i.id,i.store_id,p.title,i.unit,i.price_minor,i.currency,
  greatest(q.central_qty,b.max_qty) AS stock_qty,q.central_qty AS central_stock_qty,
  jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,
   'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,
   'stockQty',greatest(q.central_qty,b.max_qty),'centralStockQty',q.central_qty,
   'pickupStock',coalesce(b.balances,'[]'::jsonb))
   || jsonb_strip_nulls(jsonb_build_object('category',catalog.public_offer_category(p.shared_variant_id),
      'comparisonPrice',catalog.fixed_pack_comparison(i.stock_id,i.price_minor))) AS offer
 FROM merchants.published_stores store
 JOIN catalog.store_items i ON i.store_id=store.id AND i.available
  AND NOT EXISTS (SELECT FROM inventory.variable_sale_units measured WHERE measured.stock_id=i.stock_id)
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
 JOIN inventory.stock s ON s.id=i.stock_id
 CROSS JOIN LATERAL (SELECT inventory.saleable_lot_qty(s.id,s.available_qty) AS central_qty) q
 CROSS JOIN LATERAL (
  SELECT max(inventory.saleable_lot_qty(located.id,located.available_qty)) AS max_qty,
   jsonb_agg(jsonb_build_object('branchId',located.branch_id,
    'stockQty',inventory.saleable_lot_qty(located.id,located.available_qty))
    ORDER BY located.branch_id) AS balances
  FROM inventory.stock located
  JOIN merchants.available_pickup_branches pub ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
  WHERE store.pickup_enabled AND located.parent_stock_id=s.id
   AND inventory.saleable_lot_qty(located.id,located.available_qty)>0
 ) b
 WHERE greatest(q.central_qty,b.max_qty)>0;
GRANT SELECT ON TABLE catalog.public_store_items TO scope_runtime;
