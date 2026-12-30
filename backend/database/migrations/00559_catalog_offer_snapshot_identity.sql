-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION catalog.offer_snapshot_identity(target bigint) RETURNS text
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT encode(sha256(convert_to(jsonb_build_object(
  'identity',catalog.allergen_identity_version(i.id),
  'pack',(SELECT jsonb_build_object('kind',f.kind,'baseAmount',f.base_amount)
          FROM inventory.fixed_sale_packs f WHERE f.stock_id=i.stock_id)
 )::text,'UTF8')),'hex')
 FROM catalog.store_items i WHERE i.id=target AND catalog.allergen_identity_version(i.id) IS NOT NULL;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.offer_snapshot_identity(target bigint) FROM PUBLIC;

CREATE OR REPLACE VIEW catalog.public_store_items AS
 SELECT i.id,i.store_id,p.title,i.unit,i.price_minor,i.currency,
  greatest(q.central_qty,b.max_qty) AS stock_qty,q.central_qty AS central_stock_qty,
  jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,
   'content',(SELECT sp.content FROM catalog.products sp JOIN catalog.variants sv ON sv.product_id=sp.id WHERE sv.id=p.id),
   'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,
   'stockQty',greatest(q.central_qty,b.max_qty),'centralStockQty',q.central_qty,
   'pickupStock',coalesce(b.balances,'[]'::jsonb))
   || jsonb_strip_nulls(jsonb_build_object('category',catalog.public_offer_category(p.id),
      'comparisonPrice',catalog.fixed_pack_comparison(i.stock_id,i.price_minor)))
   || jsonb_strip_nulls(jsonb_build_object('purchaseLimit',i.purchase_limit,'orderingHours',i.ordering_hours,'orderingHoursOpen',catalog.offer_hours_open(i.ordering_hours),'preparationNoteAllowed',CASE WHEN catalog.offer_preparation_note_allowed(i.store_id,i.id) THEN true END,'preparationNoteIdentityVersion',CASE WHEN catalog.offer_preparation_note_allowed(i.store_id,i.id) THEN catalog.allergen_identity_version(i.id) END)) || jsonb_build_object('catalogIdentityVersion',catalog.offer_snapshot_identity(i.id)) AS offer
 FROM merchants.published_stores store
 JOIN catalog.store_items i ON i.store_id=store.id AND i.available
  AND NOT EXISTS (SELECT FROM inventory.variable_sale_units measured WHERE measured.stock_id=i.stock_id)
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variant_details p ON p.id=k.variant_id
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
