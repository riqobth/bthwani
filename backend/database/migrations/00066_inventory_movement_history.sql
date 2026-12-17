-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION inventory.stock_movements_page(target_stock uuid, before_id bigint)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
    SELECT jsonb_build_object(
      'movements',coalesce(jsonb_agg(row_data ORDER BY id DESC) FILTER (WHERE n<=20),'[]'::jsonb),
      'more',count(*)>20)
    FROM (
      SELECT m.id,row_number() OVER(ORDER BY m.id DESC) AS n,
        jsonb_build_object('id',m.id::text,'orderId',m.order_id,'kind',m.kind,'origin',m.origin,
          'previousUnit',m.previous_unit,'unit',m.unit,'availableBefore',m.available_before,
          'availableAfter',m.available_after,'quantity',m.quantity,'recordedAt',m.recorded_at) AS row_data
      FROM inventory.movements m WHERE m.stock_id=target_stock AND m.id<=coalesce(before_id-1,9223372036854775807::bigint)
      ORDER BY m.id DESC LIMIT 21
    ) recent;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_stock_movements(subject uuid, target_store bigint, target_item bigint, before_id bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT jsonb_build_object('storeId',o.store_id,'itemId',o.id,'stockId',i.stock_id)
      || inventory.stock_movements_page(i.stock_id,before_id)
    FROM catalog.owner_items o
    JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
    JOIN inventory.movements cursor_row ON cursor_row.id=before_id AND cursor_row.stock_id=i.stock_id
    WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_item
    LIMIT 1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.stock_movements_page(uuid,bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION inventory.owner_stock_movements(uuid,bigint,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.owner_stock_movements(uuid,bigint,bigint,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.owner_stock_detail(subject uuid, target_store bigint, target_item bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT jsonb_build_object(
      'storeId',i.store_id,'itemId',i.id,'stockId',s.id,'skuId',s.sku_id,
      'unit',s.unit,'availableQty',s.available_qty,
      'heldQty',(SELECT coalesce(sum(r.quantity::numeric),0)::text FROM inventory.reservations r WHERE r.stock_id=s.id AND r.state='held'),
      'recentReservations',r.rows,'moreReservations',r.more,
      'recentMovements',m.page->'movements','moreMovements',m.page->'more')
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
    CROSS JOIN LATERAL (SELECT inventory.stock_movements_page(s.id,NULL) AS page) m
    WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_item
    LIMIT 1;
$$;
-- +goose StatementEnd
