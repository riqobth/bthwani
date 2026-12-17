-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION inventory.stock_reservations_page(target_stock uuid, before_at timestamptz, before_order bigint)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
    SELECT jsonb_build_object(
      'reservations',coalesce(jsonb_agg(row_data ORDER BY recorded_at DESC,order_id DESC) FILTER (WHERE n<=20),'[]'::jsonb),
      'more',count(*)>20)
    FROM (
      SELECT r.recorded_at,r.order_id,row_number() OVER (ORDER BY r.recorded_at DESC,r.order_id DESC) AS n,
        jsonb_build_object('orderId',r.order_id,'quantity',r.quantity,'unit',r.unit,
          'state',r.state,'origin',r.origin,'recordedAt',r.recorded_at,'resolvedAt',r.resolved_at) AS row_data
      FROM inventory.reservations r
      WHERE r.stock_id=target_stock
        AND (r.recorded_at,r.order_id)<=(coalesce(before_at,'infinity'::timestamptz),coalesce(before_order-1,9223372036854775807::bigint))
      ORDER BY r.recorded_at DESC,r.order_id DESC LIMIT 21
    ) recent;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.stock_reservations_page(uuid,timestamptz,bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_stock_reservations(subject uuid, target_store bigint, target_item bigint, before_order bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT jsonb_build_object('storeId',i.store_id,'itemId',i.id,'stockId',i.stock_id)
      || inventory.stock_reservations_page(i.stock_id,anchor.recorded_at,anchor.order_id)
    FROM catalog.owner_items o
    JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
    JOIN inventory.reservations anchor ON anchor.stock_id=i.stock_id AND anchor.order_id=before_order
    WHERE o.provider_subject=subject AND i.store_id=target_store AND i.id=target_item
    LIMIT 1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.owner_stock_reservations(uuid,bigint,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.owner_stock_reservations(uuid,bigint,bigint,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.owner_stock_detail(subject uuid, target_store bigint, target_item bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT jsonb_build_object(
      'storeId',i.store_id,'itemId',i.id,'stockId',s.id,'skuId',s.sku_id,
      'unit',s.unit,'availableQty',s.available_qty,
      'heldQty',(SELECT coalesce(sum(r.quantity::numeric),0)::text FROM inventory.reservations r WHERE r.stock_id=s.id AND r.state='held'),
      'recentReservations',r.page->'reservations','moreReservations',r.page->'more',
      'recentMovements',m.page->'movements','moreMovements',m.page->'more')
    FROM catalog.owner_items o
    JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
    JOIN inventory.stock s ON s.id=i.stock_id
    CROSS JOIN LATERAL (SELECT inventory.stock_reservations_page(s.id,NULL,NULL) AS page) r
    CROSS JOIN LATERAL (SELECT inventory.stock_movements_page(s.id,NULL) AS page) m
    WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_item
    LIMIT 1;
$$;
-- +goose StatementEnd
