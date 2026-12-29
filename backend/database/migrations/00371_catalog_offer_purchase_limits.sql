-- +goose Up
ALTER TABLE catalog.store_items ADD COLUMN purchase_limit integer CHECK (purchase_limit IS NULL OR purchase_limit>0);

CREATE VIEW catalog.owner_offer_purchase_limits AS
 SELECT o.provider_subject,o.store_id,o.id,o.revision,i.purchase_limit,
  i.unit::text AS unit
 FROM catalog.owner_items_all o JOIN catalog.store_items i ON i.id=o.id;
GRANT SELECT ON TABLE catalog.owner_offer_purchase_limits TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.set_offer_purchase_limit(subject uuid,target_store bigint,target_item bigint,expected bigint,maximum integer) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE current_item catalog.store_items%ROWTYPE;
BEGIN
 IF expected IS NULL OR expected<1 OR (maximum IS NOT NULL AND maximum<1) THEN RETURN -2; END IF;
 SELECT i.* INTO current_item FROM catalog.store_items i
 JOIN merchants.store_owners o ON o.store_id=i.store_id
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.store_id=i.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
 WHERE l.provider_subject=subject AND i.store_id=target_store AND i.id=target_item
 FOR UPDATE OF i FOR SHARE OF o,m,l,g;
 IF NOT FOUND THEN RETURN 0; END IF;
 IF current_item.revision<>expected THEN
  IF current_item.revision-1=expected AND current_item.purchase_limit IS NOT DISTINCT FROM maximum THEN
   RETURN current_item.revision;
  END IF;
  RETURN -1;
 END IF;
 IF current_item.purchase_limit IS NOT DISTINCT FROM maximum THEN RETURN current_item.revision; END IF;
 IF current_item.revision=9223372036854775807 THEN RETURN -1; END IF;
 UPDATE catalog.store_items SET purchase_limit=maximum,revision=revision+1 WHERE id=target_item;
 RETURN expected+1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.set_offer_purchase_limit(subject uuid,target_store bigint,target_item bigint,expected bigint,maximum integer) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.set_offer_purchase_limit(subject uuid,target_store bigint,target_item bigint,expected bigint,maximum integer) TO scope_runtime;

CREATE OR REPLACE VIEW catalog.public_store_items AS
 SELECT i.id,i.store_id,p.title,i.unit,i.price_minor,i.currency,
  greatest(q.central_qty,b.max_qty) AS stock_qty,q.central_qty AS central_stock_qty,
  jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,
   'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,
   'stockQty',greatest(q.central_qty,b.max_qty),'centralStockQty',q.central_qty,
   'pickupStock',coalesce(b.balances,'[]'::jsonb))
   || jsonb_strip_nulls(jsonb_build_object('category',catalog.public_offer_category(p.id),
      'comparisonPrice',catalog.fixed_pack_comparison(i.stock_id,i.price_minor)))
   || jsonb_strip_nulls(jsonb_build_object('purchaseLimit',i.purchase_limit)) AS offer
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

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_variable_offer(target_store bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('storeId',i.store_id,'itemId',i.id,'title',p.title,'kind',v.kind,
  'baseUnit',inventory.measured_base_unit(v.kind),'basisBase',v.basis_base,
  'rateMinor',i.price_minor,'currency',i.currency,'revision',terms.revision::text,
  'availableBase',greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty),
  'centralAvailableBase',inventory.saleable_lot_qty(s.id,s.available_qty),
  'pickupStock',coalesce(b.balances,'[]'::jsonb))
  || jsonb_strip_nulls(jsonb_build_object('purchaseLimit',i.purchase_limit))
 FROM merchants.published_stores store
 JOIN catalog.store_items i ON i.store_id=store.id AND i.available
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variant_details p ON p.id=k.variant_id
 JOIN inventory.stock s ON s.id=i.stock_id
 JOIN inventory.variable_sale_units v ON v.stock_id=s.id
 JOIN catalog.variable_offer_terms terms ON terms.item_id=i.id
 CROSS JOIN LATERAL (
  SELECT max(inventory.saleable_lot_qty(located.id,located.available_qty)) AS max_qty,
   jsonb_agg(jsonb_build_object('branchId',located.branch_id,
     'availableBase',inventory.saleable_lot_qty(located.id,located.available_qty)) ORDER BY located.branch_id) AS balances
  FROM inventory.stock located JOIN merchants.available_pickup_branches pub
   ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
  WHERE store.pickup_enabled AND located.parent_stock_id=s.id
   AND inventory.saleable_lot_qty(located.id,located.available_qty)>0
 ) b
 WHERE store.id=target_store AND i.id=target_item
  AND greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty)>0;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_variable_offer(target_store bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_variable_offer(target_store bigint, target_item bigint) TO scope_runtime;


-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_bundle_recipe(target uuid, target_store bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb; capacity bigint; n integer; currencies integer; total numeric;
BEGIN
 IF NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=target_store) THEN RETURN NULL; END IF;
 IF NOT EXISTS(SELECT FROM catalog.bundle_recipes r JOIN catalog.bundle_publications b ON b.recipe_id=r.id
  WHERE r.id=target AND r.store_id=target_store AND b.published) THEN RETURN NULL; END IF;
 WITH lines AS MATERIALIZED (
  SELECT c.quantity,i.id,i.store_id,i.unit,i.price_minor,i.currency,p.title,i.stock_id,i.purchase_limit,
   greatest(0,inventory.saleable_lot_qty(s.id,s.available_qty)) AS saleable
  FROM catalog.bundle_recipe_components c
  JOIN catalog.store_items i ON i.id=c.item_id AND i.store_id=c.store_id AND i.available
  JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
  JOIN catalog.variant_details p ON p.id=k.variant_id
  JOIN inventory.stock s ON s.id=i.stock_id
  WHERE c.recipe_id=target AND c.store_id=target_store
 ), demands AS (
  SELECT stock_id,sum(quantity::bigint) demand,min(saleable) saleable FROM lines GROUP BY stock_id
 )
 SELECT least((SELECT min(floor(saleable::numeric/demand))::bigint FROM demands),
   min(floor(purchase_limit::numeric/quantity))::bigint),count(*)::integer,count(DISTINCT currency)::integer,
  sum(price_minor::numeric*quantity),jsonb_agg(jsonb_build_object('quantity',quantity,'offer',
   jsonb_build_object('id',id,'storeId',store_id,'title',title,'unit',unit,'priceMinor',price_minor,
    'currency',currency,'stockQty',saleable)||jsonb_strip_nulls(jsonb_build_object('purchaseLimit',purchase_limit))) ORDER BY id)
 INTO capacity,n,currencies,total,result FROM lines;
 IF capacity IS NULL OR capacity<1 OR n<>(SELECT count(*) FROM catalog.bundle_recipe_components WHERE recipe_id=target)
 OR currencies<>1 OR total>9007199254740991 THEN RETURN NULL; END IF;
 RETURN jsonb_build_object('id',target,'name',(SELECT name FROM catalog.bundle_recipes WHERE id=target),
  'components',result,'maxBundles',capacity);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_bundle_recipe(target uuid, target_store bigint) FROM PUBLIC;
