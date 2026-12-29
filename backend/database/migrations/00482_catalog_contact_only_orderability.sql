-- +goose Up
-- Contact-only Stores cannot accept orders or trigger orderability alerts.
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
   AND NOT coalesce((merchants.public_store_business_contact(i.store_id)->>'contactOnly')::boolean,false)
   AND ((NOT i.measured AND EXISTS(SELECT FROM catalog.public_store_items WHERE id=target))
     OR (i.measured AND coalesce((catalog.public_variable_offer(i.store_id,i.id)->>'availableBase')::bigint,0)
        >=1000/gcd(i.price_minor,1000::bigint)))
   AND EXISTS(SELECT FROM merchants.published_stores s WHERE s.id=i.store_id AND s.accepting_orders)
   AND merchants.store_schedule_open(i.store_id,t.at)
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
