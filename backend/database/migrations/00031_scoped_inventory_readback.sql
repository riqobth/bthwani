-- +goose Up
-- One scoped read snapshot from the Inventory owner. The existing owner_items
-- projection is the same authority used by the Merchant catalogue.
-- +goose StatementBegin
CREATE FUNCTION inventory.owner_stock_detail(subject uuid, target_store bigint, target_item bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT jsonb_build_object(
      'storeId',i.store_id,'itemId',i.id,'stockId',s.id,'skuId',s.sku_id,
      'unit',s.unit,'availableQty',s.available_qty,
      'heldQty',(SELECT coalesce(sum(r.quantity::numeric),0)::text FROM inventory.reservations r WHERE r.stock_id=s.id AND r.state='held'),
      'recentReservations',r.rows,'moreReservations',r.more,
      'recentMovements',m.rows,'moreMovements',m.more)
    FROM catalog.owner_items o
    JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
    JOIN inventory.stock s ON s.id=i.stock_id
    CROSS JOIN LATERAL (
      SELECT coalesce(jsonb_agg(row_data ORDER BY n) FILTER (WHERE n<=20),'[]'::jsonb) AS rows,count(*)>20 AS more
      FROM (
        SELECT row_number() OVER(ORDER BY r.recorded_at DESC,r.order_id DESC) AS n,
          jsonb_build_object('orderId',r.order_id,'quantity',r.quantity,'unit',r.unit,
           'state',r.state,'origin',r.origin,'recordedAt',r.recorded_at,'resolvedAt',r.resolved_at) AS row_data
        FROM inventory.reservations r WHERE r.stock_id=s.id
        ORDER BY r.recorded_at DESC,r.order_id DESC LIMIT 21
      ) recent
    ) r
    CROSS JOIN LATERAL (
      SELECT coalesce(jsonb_agg(row_data ORDER BY n) FILTER (WHERE n<=20),'[]'::jsonb) AS rows,count(*)>20 AS more
      FROM (
        SELECT row_number() OVER(ORDER BY m.id DESC) AS n,
          jsonb_build_object('id',m.id::text,'orderId',m.order_id,'kind',m.kind,'origin',m.origin,
           'previousUnit',m.previous_unit,'unit',m.unit,'availableBefore',m.available_before,
           'availableAfter',m.available_after,'quantity',m.quantity,'recordedAt',m.recorded_at) AS row_data
        FROM inventory.movements m WHERE m.stock_id=s.id ORDER BY m.id DESC LIMIT 21
      ) recent
    ) m
    WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_item
    LIMIT 1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.owner_stock_detail(uuid,bigint,bigint) FROM PUBLIC;
GRANT USAGE ON SCHEMA inventory TO scope_runtime;
GRANT EXECUTE ON FUNCTION inventory.owner_stock_detail(uuid,bigint,bigint) TO scope_runtime;
CREATE INDEX inventory_reservations_recent_idx ON inventory.reservations(stock_id,recorded_at DESC,order_id DESC);
