-- +goose Up
-- Published offers remain identifiable when their stock is unavailable.
CREATE VIEW catalog.alertable_store_items AS
 SELECT i.id,i.store_id,p.title,i.stock_id,i.price_minor,i.currency,
  EXISTS(SELECT FROM inventory.variable_sale_units measured WHERE measured.stock_id=i.stock_id) AS measured
 FROM merchants.published_stores store
 JOIN catalog.store_items i ON i.store_id=store.id AND i.available
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variant_details p ON p.id=k.variant_id;

-- +goose StatementBegin
CREATE FUNCTION catalog.offer_stock_sources(target bigint) RETURNS TABLE(stock_id uuid,sufficient boolean,selectable boolean)
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 -- Record physical saleability separately from branch visibility and Store pauses.
 WITH offer AS (
  SELECT i.stock_id,CASE WHEN EXISTS(SELECT FROM inventory.variable_sale_units WHERE stock_id=i.stock_id)
   THEN 1000/gcd(i.price_minor,1000::bigint) ELSE 1 END AS minimum
  FROM catalog.store_items i WHERE i.id=target
 ), sources AS (
  SELECT root.id,root.available_qty,true AS selectable FROM offer
   JOIN inventory.stock root ON root.id=offer.stock_id
  UNION ALL
  SELECT located.id,located.available_qty,EXISTS(
   SELECT FROM merchants.store_branches b WHERE b.store_id=located.branch_store_id
    AND b.id=located.branch_id AND b.enabled AND b.pickup_public)
  FROM offer JOIN inventory.stock located ON located.parent_stock_id=offer.stock_id
 )
 SELECT s.id,inventory.saleable_lot_qty(s.id,s.available_qty)>=offer.minimum,s.selectable
 FROM sources s CROSS JOIN offer;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.offer_stock_sources(target bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.offer_in_stock(target bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT EXISTS(SELECT FROM catalog.offer_stock_sources(target) WHERE sufficient AND selectable);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.offer_in_stock(target bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.offer_orderable(target bigint) RETURNS boolean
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
