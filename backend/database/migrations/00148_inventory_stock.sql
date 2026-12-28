-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION inventory.initialize_available(target_sku uuid, stock_unit text, quantity integer) RETURNS uuid
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE new_stock uuid;
BEGIN
    INSERT INTO inventory.stock (sku_id,unit,available_qty)
    VALUES (target_sku,stock_unit,quantity) RETURNING id INTO new_stock;
    INSERT INTO inventory.movements (stock_id,kind,origin,unit,available_after)
    VALUES (new_stock,'opening','native',stock_unit,quantity);
    RETURN new_stock;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.initialize_available(target_sku uuid, stock_unit text, quantity integer) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.is_variable_offer(target_store bigint, target_item bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT EXISTS(SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
   WHERE i.store_id=target_store AND i.id=target_item);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.is_variable_offer(target_store bigint, target_item bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_order_stock_review(subject uuid, target_store bigint, target_order bigint, after_id uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE lots jsonb; next_id uuid;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS (
  SELECT FROM commerce.orders o WHERE o.id=target_order AND o.store_id=target_store
 ) THEN RETURN '404'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('lotId',id,'code',code,'unit',unit,
  'expiresOn',to_char(expires_on,'YYYY-MM-DD'),'quantity',quantity) ORDER BY id),'[]'::jsonb)
 INTO lots FROM (
  SELECT l.id,l.code,l.unit,l.expires_on,sum((entry->>'quantity')::bigint) AS quantity FROM inventory.reservations r
  JOIN inventory.reservation_lot_allocations a ON a.order_id=r.order_id AND a.stock_id=r.stock_id
  CROSS JOIN LATERAL jsonb_array_elements(a.lots) entry
  JOIN inventory.stock_lots l ON l.id=(entry->>'lotId')::uuid
  WHERE r.order_id=target_order AND r.state='held'
    AND (entry->>'quantity')::integer>0
    AND l.expires_on<timezone('Asia/Aden',statement_timestamp())::date
    AND (after_id IS NULL OR l.id>after_id)
  GROUP BY l.id,l.code,l.unit,l.expires_on ORDER BY l.id LIMIT 101
 ) held;
 IF jsonb_array_length(lots)>100 THEN
  lots:=lots-100;
  next_id:=(lots->99->>'lotId')::uuid;
 END IF;
 RETURN jsonb_build_object('orderId',target_order,'lots',lots,'next',next_id);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.owner_order_stock_review(subject uuid, target_store bigint, target_order bigint, after_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_order_stock_review(subject uuid, target_store bigint, target_order bigint, after_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_stock_detail(subject uuid, target_store bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION inventory.owner_stock_detail(subject uuid, target_store bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_stock_detail(subject uuid, target_store bigint, target_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_stock_locations(subject uuid, target_store bigint, target_offer bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object('storeId',o.store_id,'itemId',o.id,'stockId',s.id,'unit',s.unit,
      'availableQty',s.available_qty,'revision',o.revision::text,
      'branches',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',b.id,'name',b.name,'enabled',b.enabled,
            'availableQty',coalesce(bs.available_qty,0),
            'heldQty',(SELECT coalesce(sum(r.quantity::numeric),0)::text FROM inventory.reservations r
                       WHERE r.stock_id=bs.id AND r.state='held'),
            'countBasis',CASE WHEN bs.id IS NULL THEN NULL ELSE jsonb_build_object('stockId',bs.id,
              'expectedMovement',(SELECT max(m.id)::text FROM inventory.movements m WHERE m.stock_id=bs.id)) END)
          ORDER BY b.name,b.id),'[]'::jsonb)
          FROM merchants.store_branches b
          LEFT JOIN inventory.stock bs ON bs.parent_stock_id=s.id AND bs.branch_id=b.id
          WHERE b.store_id=o.store_id),
      'lastTransfer',(SELECT t.receipt FROM inventory.branch_transfers t WHERE t.stock_id=s.id
               ORDER BY t.sequence_id DESC LIMIT 1))
    FROM catalog.owner_items o JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
    JOIN inventory.stock s ON s.id=i.stock_id
    WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_offer;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.owner_stock_locations(subject uuid, target_store bigint, target_offer bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_stock_locations(subject uuid, target_store bigint, target_offer bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_stock_movements(subject uuid, target_store bigint, target_item bigint, before_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object('storeId',o.store_id,'itemId',o.id,'stockId',i.stock_id)
      || inventory.stock_movements_page(i.stock_id,before_id)
    FROM catalog.owner_items o
    JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
    JOIN inventory.movements cursor_row ON cursor_row.id=before_id AND cursor_row.stock_id=i.stock_id
    WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_item
    LIMIT 1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.owner_stock_movements(subject uuid, target_store bigint, target_item bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_stock_movements(subject uuid, target_store bigint, target_item bigint, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.replenishment_evidence(subject uuid, target_store bigint, target_offer bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 -- All evidence is read in one statement snapshot, including the current unit.
 WITH root AS (
  SELECT s.* FROM catalog.store_items i JOIN inventory.stock s ON s.id=i.stock_id
  WHERE i.store_id=target_store AND i.id=target_offer AND s.parent_stock_id IS NULL
 ), boundary AS (
  SELECT r.*, (SELECT max(recorded_at) FROM inventory.movements WHERE stock_id=r.id AND kind='unit_recount') AS unit_since,
   (SELECT coalesce(max(id),0) FROM inventory.movements WHERE stock_id=r.id AND kind='unit_recount') AS epoch,
   (SELECT min(recorded_at) FROM inventory.movements WHERE stock_id=r.id AND kind='opening') AS opened
  FROM root r
 ), basis AS (
  SELECT b.*, greatest(0,least(28,coalesce(floor(extract(epoch FROM
   (statement_timestamp()-greatest(b.opened,b.unit_since)))/86400)::integer,0))) AS days FROM boundary b
 ), pool AS (
  SELECT s.id,s.available_qty FROM inventory.stock s CROSS JOIN basis r
  LEFT JOIN merchants.store_branches b ON b.store_id=s.branch_store_id AND b.id=s.branch_id
  WHERE (s.id=r.id OR (s.parent_stock_id=r.id AND b.enabled)) AND s.unit=r.unit
 ), progress AS (
  SELECT p.unit,p.stock_unit_epoch,
   p.quantity::numeric-coalesce((SELECT sum(t.quantity::numeric) FROM inventory.purchase_order_receipts l
    JOIN inventory.stock_receipts t ON t.request_id=l.receipt_id WHERE l.order_id=p.id),0)
   -coalesce((SELECT c.quantity FROM inventory.purchase_order_cancellations c WHERE c.order_id=p.id),0) AS remaining
  FROM inventory.purchase_orders p JOIN basis r ON p.stock_id=r.id
  WHERE p.store_id=target_store
 )
 SELECT jsonb_build_object('storeId',target_store,'itemId',target_offer,'stockId',r.id,'unit',r.unit,
  'historyDays',r.days,'unitEpoch',r.epoch::text,
  'available',coalesce((SELECT sum(inventory.saleable_lot_qty(id,available_qty)::numeric) FROM pool),0)::text,
  'consumed',coalesce((SELECT sum(m.quantity::numeric) FROM inventory.movements m
   JOIN inventory.stock s ON s.id=m.stock_id
   WHERE (s.id=r.id OR s.parent_stock_id=r.id) AND m.unit=r.unit AND m.kind='consume'
   AND m.origin='native' AND m.id>r.epoch AND m.recorded_at>statement_timestamp()-make_interval(days=>r.days)
   AND m.recorded_at<=statement_timestamp()),0)::text,
  'incoming',coalesce((SELECT sum(remaining) FROM progress WHERE remaining>0 AND unit=r.unit
    AND stock_unit_epoch=r.epoch),0)::text,
  'unverifiedOrders',(SELECT count(*)::text FROM progress WHERE remaining>0 AND
    (unit<>r.unit OR stock_unit_epoch<>r.epoch)))
 INTO result FROM basis r;
 RETURN coalesce(result,'404'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.replenishment_evidence(subject uuid, target_store bigint, target_offer bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.replenishment_evidence(subject uuid, target_store bigint, target_offer bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.stock_movements_page(target_stock uuid, before_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION inventory.stock_movements_page(target_stock uuid, before_id bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.recount_available(target_stock uuid, stock_unit text, new_quantity integer) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE old_stock inventory.stock%ROWTYPE;
BEGIN
 SELECT * INTO STRICT old_stock FROM inventory.stock WHERE id=target_stock FOR UPDATE;
 IF old_stock.unit=stock_unit AND old_stock.available_qty=new_quantity THEN RETURN; END IF;
 IF inventory.has_counted_lots(target_stock) OR inventory.stock_in_delivery_custody(target_stock) THEN
  RAISE EXCEPTION 'Allocation-specific count required' USING ERRCODE='40001';
 END IF;
 IF old_stock.unit<>stock_unit AND EXISTS(
  SELECT FROM inventory.reservations WHERE stock_id=target_stock AND state='held'
 ) THEN RAISE EXCEPTION 'Cannot relabel held stock'; END IF;
 UPDATE inventory.stock SET unit=stock_unit,available_qty=new_quantity WHERE id=target_stock;
 INSERT INTO inventory.movements(stock_id,kind,origin,previous_unit,unit,available_before,available_after)
 VALUES(target_stock,CASE WHEN old_stock.unit=stock_unit THEN 'recount' ELSE 'unit_recount' END,
  'native',old_stock.unit,stock_unit,old_stock.available_qty,new_quantity);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.recount_available(target_stock uuid, stock_unit text, new_quantity integer) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.define_fixed_sale_pack(target_stock uuid, kind text, base_amount bigint) RETURNS void
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
 BEGIN
  PERFORM 1 FROM inventory.stock WHERE id=target_stock AND parent_stock_id IS NULL FOR UPDATE;
  IF NOT FOUND OR kind NOT IN ('mass','volume','length') OR base_amount IS NULL OR base_amount<1
  THEN RAISE EXCEPTION 'Invalid fixed sale pack'; END IF;
  INSERT INTO inventory.fixed_sale_packs(stock_id,kind,base_amount) VALUES(target_stock,kind,base_amount);
 END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.define_fixed_sale_pack(target_stock uuid, kind text, base_amount bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.define_variable_sale_unit(target_stock uuid, kind text) RETURNS void
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
 BEGIN
  PERFORM 1 FROM inventory.stock WHERE id=target_stock AND parent_stock_id IS NULL FOR UPDATE;
  IF NOT FOUND OR kind NOT IN ('mass','volume','length') THEN RAISE EXCEPTION 'Invalid variable sale unit'; END IF;
  INSERT INTO inventory.variable_sale_units(stock_id,kind,basis_base) VALUES(target_stock,kind,1000);
 END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.define_variable_sale_unit(target_stock uuid, kind text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.preserve_measurement_evidence() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    RAISE EXCEPTION 'Inventory measurement evidence is immutable' USING ERRCODE='23514';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.preserve_measurement_evidence() FROM PUBLIC;
