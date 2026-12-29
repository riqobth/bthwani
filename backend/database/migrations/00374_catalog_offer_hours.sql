-- +goose Up
ALTER TABLE catalog.store_items ADD COLUMN ordering_hours jsonb
 CHECK (ordering_hours IS NULL OR merchants.valid_weekly_hours(ordering_hours));

CREATE VIEW catalog.owner_offer_hours AS
 SELECT o.provider_subject,o.store_id,o.id,o.revision,i.ordering_hours
 FROM catalog.owner_items_all o JOIN catalog.store_items i ON i.id=o.id;
GRANT SELECT ON TABLE catalog.owner_offer_hours TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.set_offer_hours(subject uuid,target_store bigint,target_item bigint,expected bigint,hours jsonb) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE current_item catalog.store_items%ROWTYPE;
BEGIN
 IF expected IS NULL OR expected<1 OR (hours IS NOT NULL AND NOT merchants.valid_weekly_hours(hours)) THEN RETURN -2; END IF;
 SELECT i.* INTO current_item FROM catalog.store_items i
 JOIN merchants.store_owners o ON o.store_id=i.store_id
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.store_id=i.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
 WHERE l.provider_subject=subject AND i.store_id=target_store AND i.id=target_item
 FOR UPDATE OF i FOR SHARE OF o,m,l,g;
 IF NOT FOUND THEN RETURN 0; END IF;
 IF current_item.revision<>expected THEN
  IF current_item.revision-1=expected AND current_item.ordering_hours IS NOT DISTINCT FROM hours THEN RETURN current_item.revision; END IF;
  RETURN -1;
 END IF;
 IF current_item.ordering_hours IS NOT DISTINCT FROM hours THEN RETURN current_item.revision; END IF;
 IF current_item.revision=9223372036854775807 THEN RETURN -1; END IF;
 UPDATE catalog.store_items SET ordering_hours=hours,revision=revision+1 WHERE id=target_item;
 RETURN expected+1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.set_offer_hours(subject uuid,target_store bigint,target_item bigint,expected bigint,hours jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.set_offer_hours(subject uuid,target_store bigint,target_item bigint,expected bigint,hours jsonb) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.offer_hours_open(hours jsonb) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT CASE WHEN hours IS NULL THEN NULL ELSE
  merchants.schedule_open_at(true,hours,ARRAY[]::date[],statement_timestamp()) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.offer_hours_open(hours jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.offer_hours_open(hours jsonb) TO scope_runtime;

CREATE OR REPLACE VIEW catalog.public_store_items AS
 SELECT i.id,i.store_id,p.title,i.unit,i.price_minor,i.currency,
  greatest(q.central_qty,b.max_qty) AS stock_qty,q.central_qty AS central_stock_qty,
  jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,
   'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,
   'stockQty',greatest(q.central_qty,b.max_qty),'centralStockQty',q.central_qty,
   'pickupStock',coalesce(b.balances,'[]'::jsonb))
   || jsonb_strip_nulls(jsonb_build_object('category',catalog.public_offer_category(p.id),
      'comparisonPrice',catalog.fixed_pack_comparison(i.stock_id,i.price_minor)))
   || jsonb_strip_nulls(jsonb_build_object('purchaseLimit',i.purchase_limit,'orderingHours',i.ordering_hours,'orderingHoursOpen',catalog.offer_hours_open(i.ordering_hours))) AS offer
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
  || jsonb_strip_nulls(jsonb_build_object('purchaseLimit',i.purchase_limit,'orderingHours',i.ordering_hours,'orderingHoursOpen',catalog.offer_hours_open(i.ordering_hours)))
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
CREATE OR REPLACE FUNCTION catalog.offer_orderable(target bigint) RETURNS boolean
 LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 WITH instant AS MATERIALIZED (SELECT clock_timestamp() AS at)
 SELECT EXISTS(
  SELECT FROM catalog.alertable_store_items i
  JOIN merchants.store_availability a ON a.store_id=i.store_id
  CROSS JOIN instant t
  CROSS JOIN LATERAL (SELECT finance.customer_checkout_payment_readiness(i.store_id,i.currency) AS mode) payment
  WHERE i.id=target AND catalog.offer_in_stock(target)
   AND ((NOT i.measured AND EXISTS(SELECT FROM catalog.public_store_items WHERE id=target))
     OR (i.measured AND coalesce((catalog.public_variable_offer(i.store_id,i.id)->>'availableBase')::bigint,0)
        >=1000/gcd(i.price_minor,1000::bigint)))
   AND a.accepting_orders AND merchants.store_schedule_open(i.store_id,t.at)
   AND NOT EXISTS(SELECT FROM catalog.store_items item WHERE item.id=i.id AND item.ordering_hours IS NOT NULL
    AND NOT merchants.schedule_open_at(true,item.ordering_hours,ARRAY[]::date[],t.at))
   AND ((a.platform_city_id IS NULL AND NOT EXISTS(SELECT FROM geography.city_operating_hours WHERE schedule_enabled))
     OR (a.platform_city_id IS NOT NULL AND EXISTS(SELECT FROM geography.cities c WHERE c.id=a.platform_city_id AND c.active)))
   AND ((a.pickup_enabled AND (payment.mode='wallet'
       OR (NOT i.measured AND i.price_minor=0 AND payment.mode IN ('cash','mixed')))
       AND geography.store_allowed_for_city_hours(i.store_id,a.platform_city_id,'pickup',t.at))
     OR (NOT i.measured AND i.price_minor>0 AND a.delivery_enabled
       AND (payment.mode='wallet' OR (a.platform_delivery_enabled AND
        (payment.mode='cash' OR (payment.mode='mixed' AND
          (i.price_minor>=2 OR EXISTS(SELECT FROM inventory.stock s WHERE s.id=i.stock_id
            AND inventory.saleable_lot_qty(s.id,s.available_qty)>=2))))))
       AND EXISTS(SELECT FROM inventory.stock s WHERE s.id=i.stock_id
         AND inventory.saleable_lot_qty(s.id,s.available_qty)>0)
       AND EXISTS(SELECT FROM merchants.store_service_areas sa
         JOIN geography.service_areas area ON area.id=sa.service_area_id AND area.active
         JOIN geography.cities city ON city.id=area.city_id AND city.active WHERE sa.store_id=i.store_id)
       AND geography.store_allowed_for_city_hours(i.store_id,a.platform_city_id,'delivery',t.at))));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.offer_orderable(target bigint) FROM PUBLIC;
