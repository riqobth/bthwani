-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION inventory.allocate_reservation_lots() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE original integer; lots jsonb;
BEGIN
 IF TG_OP='INSERT' THEN
  IF NEW.state<>'held' THEN RETURN NEW; END IF;
  SELECT available_qty INTO STRICT original FROM inventory.stock WHERE id=NEW.stock_id;
  lots:=inventory.take_stock_lots(NEW.stock_id,NEW.quantity,original,false);
  INSERT INTO inventory.reservation_lot_allocations VALUES(NEW.order_id,NEW.stock_id,lots);
 ELSIF OLD.state='held' AND NEW.state='released' THEN
  SELECT a.lots INTO lots FROM inventory.reservation_lot_allocations a
   WHERE a.order_id=NEW.order_id AND a.stock_id=NEW.stock_id;
  IF FOUND THEN PERFORM inventory.put_stock_lots(NEW.stock_id,lots); END IF;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.allocate_reservation_lots() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.fence_changed_reservation_lots() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE s inventory.stock%ROWTYPE;
BEGIN
 IF NEW.lots IS DISTINCT FROM OLD.lots AND EXISTS(
  SELECT FROM inventory.reservations WHERE order_id=NEW.order_id AND stock_id=NEW.stock_id AND state='held'
 ) THEN
  SELECT * INTO STRICT s FROM inventory.stock WHERE id=NEW.stock_id FOR UPDATE;
  INSERT INTO inventory.movements(stock_id,kind,origin,previous_unit,unit,available_before,available_after)
  VALUES(s.id,'recount','native',s.unit,s.unit,s.available_qty,s.available_qty);
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.fence_changed_reservation_lots() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.finish_reservation(target_order bigint, target_stock uuid, disposition text) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE old_stock inventory.stock%ROWTYPE;
        held inventory.reservations%ROWTYPE;
        resulting integer;
BEGIN
    IF disposition NOT IN ('released','consumed') THEN RAISE EXCEPTION 'Invalid reservation disposition'; END IF;
    SELECT * INTO STRICT old_stock FROM inventory.stock WHERE id=target_stock FOR UPDATE;
    SELECT * INTO STRICT held FROM inventory.reservations
    WHERE order_id=target_order AND stock_id=target_stock FOR UPDATE;
    IF held.state<>'held' OR held.unit<>old_stock.unit
    THEN RAISE EXCEPTION 'Reservation cannot be resolved'; END IF;
    resulting:=old_stock.available_qty;
    IF disposition='released' THEN
        resulting:=resulting+held.quantity;
        UPDATE inventory.stock SET available_qty=resulting WHERE id=target_stock;
    END IF;
    UPDATE inventory.reservations SET state=disposition,resolved_at=now()
    WHERE order_id=target_order AND stock_id=target_stock;
    INSERT INTO inventory.movements
        (stock_id,order_id,kind,origin,previous_unit,unit,available_before,available_after,quantity)
    VALUES(target_stock,target_order,CASE WHEN disposition='released' THEN 'release' ELSE 'consume' END,
           'native',held.unit,held.unit,old_stock.available_qty,resulting,held.quantity);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.finish_reservation(target_order bigint, target_stock uuid, disposition text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_stock_reservations(subject uuid, target_store bigint, target_item bigint, before_order bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object('storeId',i.store_id,'itemId',i.id,'stockId',i.stock_id)
      || inventory.stock_reservations_page(i.stock_id,anchor.recorded_at,anchor.order_id)
    FROM catalog.owner_items o
    JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
    JOIN inventory.reservations anchor ON anchor.stock_id=i.stock_id AND anchor.order_id=before_order
    WHERE o.provider_subject=subject AND i.store_id=target_store AND i.id=target_item
    LIMIT 1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.owner_stock_reservations(subject uuid, target_store bigint, target_item bigint, before_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_stock_reservations(subject uuid, target_store bigint, target_item bigint, before_order bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.reserve(target_order bigint, target_stock uuid, stock_unit text, demand integer) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE old_stock inventory.stock%ROWTYPE;
BEGIN
    SELECT * INTO STRICT old_stock FROM inventory.stock WHERE id=target_stock FOR UPDATE;
    IF demand<=0 OR old_stock.unit<>stock_unit OR old_stock.available_qty<demand
    THEN RAISE EXCEPTION 'Invalid stock reservation'; END IF;
    INSERT INTO inventory.reservations(order_id,stock_id,unit,quantity,state,origin)
    VALUES(target_order,target_stock,stock_unit,demand,'held','native');
    UPDATE inventory.stock SET available_qty=available_qty-demand WHERE id=target_stock;
    INSERT INTO inventory.movements
        (stock_id,order_id,kind,origin,previous_unit,unit,available_before,available_after,quantity)
    VALUES(target_stock,target_order,'reserve','native',stock_unit,stock_unit,
           old_stock.available_qty,old_stock.available_qty-demand,demand);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.reserve(target_order bigint, target_stock uuid, stock_unit text, demand integer) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.stock_reservations_page(target_stock uuid, before_at timestamp with time zone, before_order bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION inventory.stock_reservations_page(target_stock uuid, before_at timestamp with time zone, before_order bigint) FROM PUBLIC;
