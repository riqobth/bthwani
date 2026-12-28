-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION catalog.fixed_pack_comparison(stock uuid, price bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('kind',kind,'priceMinor',(price::numeric*1000/base_amount)::bigint)
 FROM inventory.fixed_sale_packs WHERE stock_id=stock
 AND mod(price::numeric*1000,base_amount)=0
 AND price::numeric*1000/base_amount BETWEEN 0 AND 9007199254740991;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.fixed_pack_comparison(stock uuid, price bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.marketplace_variable_barcode_offers(code text, after_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(page.offer ORDER BY page.id),'[]'::jsonb)
 FROM (SELECT i.id,catalog.public_variable_offer(i.store_id,i.id) AS offer
  FROM catalog.effective_sku_gtins g
  JOIN merchants.discoverable_stores store ON store.id=g.store_id
  JOIN catalog.store_items i ON i.store_id=g.store_id AND i.sku_id=g.sku_id
  JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  WHERE g.gtin=code AND catalog.valid_gtin(code) AND i.id>after_id
    AND catalog.public_variable_offer(i.store_id,i.id) IS NOT NULL
  ORDER BY i.id LIMIT 24) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.marketplace_variable_barcode_offers(code text, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.marketplace_variable_barcode_offers(code text, after_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.owner_variable_offer(subject uuid, target_store bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('storeId',o.store_id,'itemId',o.id,'title',o.title,'kind',v.kind,
  'baseUnit',inventory.measured_base_unit(v.kind),'basisBase',v.basis_base,
  'rateMinor',o.price_minor,'currency',o.currency,'revision',terms.revision::text,
  'availableBase',greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty),
  'centralAvailableBase',inventory.saleable_lot_qty(s.id,s.available_qty),
  'pickupStock',coalesce(b.balances,'[]'::jsonb),'stockId',s.id,'available',o.available)
 FROM catalog.owner_items_all o JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
 JOIN inventory.stock s ON s.id=i.stock_id JOIN inventory.variable_sale_units v ON v.stock_id=s.id
 JOIN catalog.variable_offer_terms terms ON terms.item_id=i.id
 CROSS JOIN LATERAL (
  SELECT max(inventory.saleable_lot_qty(located.id,located.available_qty)) AS max_qty,
   jsonb_agg(jsonb_build_object('branchId',located.branch_id,
     'availableBase',inventory.saleable_lot_qty(located.id,located.available_qty)) ORDER BY located.branch_id) AS balances
  FROM inventory.stock located JOIN merchants.available_pickup_branches pub
   ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
  JOIN merchants.store_availability a ON a.store_id=pub.store_id AND a.pickup_enabled
  WHERE located.parent_stock_id=s.id AND inventory.saleable_lot_qty(located.id,located.available_qty)>0
 ) b
 WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_item;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.owner_variable_offer(subject uuid, target_store bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.owner_variable_offer(subject uuid, target_store bigint, target_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.owner_variable_offers(subject uuid, target_store bigint, after_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(page.offer ORDER BY page.id),'[]'::jsonb)
 FROM (SELECT o.id,catalog.owner_variable_offer(subject,target_store,o.id) AS offer
  FROM catalog.owner_items_all o JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
  JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id>after_id
  ORDER BY o.id LIMIT 24) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.owner_variable_offers(subject uuid, target_store bigint, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.owner_variable_offers(subject uuid, target_store bigint, after_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_variable_offer(target_store bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('storeId',i.store_id,'itemId',i.id,'title',p.title,'kind',v.kind,
  'baseUnit',inventory.measured_base_unit(v.kind),'basisBase',v.basis_base,
  'rateMinor',i.price_minor,'currency',i.currency,'revision',terms.revision::text,
  'availableBase',greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty),
  'centralAvailableBase',inventory.saleable_lot_qty(s.id,s.available_qty),
  'pickupStock',coalesce(b.balances,'[]'::jsonb))
 FROM merchants.published_stores store
 JOIN catalog.store_items i ON i.store_id=store.id AND i.available
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variants variant ON variant.id=k.variant_id AND variant.store_id=k.store_id
 JOIN catalog.effective_products p ON p.id=variant.product_id AND p.store_id=variant.store_id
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
CREATE FUNCTION catalog.public_variable_offers(target_store bigint, after_id bigint, code text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(page.offer ORDER BY page.id),'[]'::jsonb)
 FROM (SELECT i.id,catalog.public_variable_offer(target_store,i.id) AS offer
  FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  WHERE i.store_id=target_store AND i.id>after_id AND
    (code IS NULL OR (catalog.valid_gtin(code) AND EXISTS(SELECT FROM catalog.effective_sku_gtins g
      WHERE g.store_id=i.store_id AND g.sku_id=i.sku_id AND g.gtin=code)))
    AND catalog.public_variable_offer(target_store,i.id) IS NOT NULL
  ORDER BY i.id LIMIT 24) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_variable_offers(target_store bigint, after_id bigint, code text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_variable_offers(target_store bigint, after_id bigint, code text) TO scope_runtime;
