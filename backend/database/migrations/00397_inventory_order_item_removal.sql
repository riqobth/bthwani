-- +goose Up
-- Original reserve movements remain immutable. The adjustment preserves the
-- before/after hold and lot facts when the live reservation is reduced.
ALTER TABLE inventory.reservations DROP CONSTRAINT reservations_state_check;
ALTER TABLE inventory.reservations ADD CONSTRAINT reservations_state_check
 CHECK(state IN ('held','released','consumed','removed'));

CREATE TABLE inventory.order_item_removal_adjustments (
 proposal_id uuid NOT NULL REFERENCES commerce.order_item_removal_proposals(id),
 stock_id uuid NOT NULL,
 order_id bigint NOT NULL,
 item_ids bigint[] NOT NULL CHECK(cardinality(item_ids)>0),
 quantity_before integer NOT NULL CHECK(quantity_before>0),
 removed_quantity integer NOT NULL CHECK(removed_quantity>0 AND removed_quantity<=quantity_before),
 lots_before jsonb NOT NULL CHECK(jsonb_typeof(lots_before)='array'),
 lots_after jsonb NOT NULL CHECK(jsonb_typeof(lots_after)='array'),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(proposal_id,stock_id),
 FOREIGN KEY(order_id,stock_id) REFERENCES inventory.reservations(order_id,stock_id)
);

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.finish_reservation(target_order bigint, target_stock uuid, disposition text) RETURNS void
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
DECLARE old_stock inventory.stock%ROWTYPE; held inventory.reservations%ROWTYPE; resulting integer;
BEGIN
 IF disposition NOT IN ('released','consumed') THEN RAISE EXCEPTION 'Invalid reservation disposition'; END IF;
 SELECT * INTO STRICT old_stock FROM inventory.stock WHERE id=target_stock FOR UPDATE;
 SELECT * INTO STRICT held FROM inventory.reservations
  WHERE order_id=target_order AND stock_id=target_stock FOR UPDATE;
 -- A fully removed reservation has no remaining stock to release or consume.
 IF held.state='removed' AND EXISTS(
  SELECT FROM inventory.order_item_removal_adjustments a
  WHERE a.order_id=target_order AND a.stock_id=target_stock AND a.removed_quantity=a.quantity_before
 ) THEN RETURN; END IF;
 IF held.state<>'held' OR held.unit<>old_stock.unit THEN RAISE EXCEPTION 'Reservation cannot be resolved'; END IF;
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
CREATE FUNCTION inventory.order_item_removal_plan(target_order bigint,items bigint[]) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE r record; held inventory.reservations%ROWTYPE; s inventory.stock%ROWTYPE;
 before_lots jsonb; after_lots jsonb; tracked bigint; lot_count integer; invalid boolean;
 plan jsonb:='[]'::jsonb;
BEGIN
 IF target_order IS NULL OR items IS NULL OR cardinality(items)=0
  OR items IS DISTINCT FROM ARRAY(SELECT DISTINCT x FROM unnest(items) x ORDER BY x)
  OR array_position(items,NULL) IS NOT NULL THEN RETURN NULL; END IF;
 PERFORM 1 FROM commerce.orders WHERE id=target_order FOR UPDATE;
 IF NOT FOUND OR (SELECT count(*) FROM commerce.effective_order_items WHERE order_id=target_order AND item_id=ANY(items))
   <>cardinality(items) THEN RETURN NULL; END IF;
 -- Match commerce.finish_order_stock and checkout: roots before locations,
 -- each in UUID order. Do not change availability for unavailable units.
 PERFORM x.id FROM inventory.stock x WHERE x.id IN (
  SELECT catalog_stock_id FROM commerce.effective_order_items WHERE order_id=target_order AND item_id=ANY(items)
 ) ORDER BY x.id FOR UPDATE OF x;
 PERFORM x.id FROM inventory.stock x WHERE x.id IN (
  SELECT stock_id FROM commerce.effective_order_items WHERE order_id=target_order AND item_id=ANY(items)
 ) ORDER BY x.id FOR UPDATE OF x;
 FOR r IN
  SELECT i.stock_id,sum(i.quantity::bigint) AS total,
   sum(i.quantity::bigint) FILTER(WHERE i.item_id=ANY(items)) AS removing,
   count(DISTINCT i.catalog_stock_id) AS roots,min(i.catalog_stock_id::text)::uuid AS root,
   bool_or(m.item_id IS NOT NULL) AS measured
  FROM commerce.effective_order_items i
  LEFT JOIN commerce.order_measured_quantities m USING(order_id,item_id)
  WHERE i.order_id=target_order AND i.stock_id IN (
   SELECT stock_id FROM commerce.effective_order_items WHERE order_id=target_order AND item_id=ANY(items)
  )
  GROUP BY i.stock_id ORDER BY i.stock_id
 LOOP
  IF r.measured OR r.roots<>1 OR r.removing IS NULL OR r.removing<1 OR r.removing>r.total
   OR r.total>2147483647 THEN RETURN NULL; END IF;
  SELECT * INTO s FROM inventory.stock WHERE id=r.stock_id;
  IF NOT FOUND OR s.catalog_stock_id<>r.root THEN RETURN NULL; END IF;
  SELECT * INTO held FROM inventory.reservations WHERE order_id=target_order AND stock_id=r.stock_id FOR UPDATE;
  IF NOT FOUND OR held.state<>'held' OR held.quantity<>r.total OR held.unit<>s.unit THEN RETURN NULL; END IF;
  SELECT a.lots INTO before_lots FROM inventory.reservation_lot_allocations a
   WHERE a.order_id=target_order AND a.stock_id=r.stock_id FOR UPDATE;
  IF NOT FOUND THEN RETURN NULL; END IF;
  SELECT coalesce(sum((v->>'quantity')::bigint),0),count(*)::integer,
   coalesce(bool_or(l.id IS NULL OR l.root_stock_id<>r.root OR l.unit<>held.unit
    OR (v->>'quantity') IS NULL OR (v->>'quantity')::bigint<1),false)
  INTO tracked,lot_count,invalid
  FROM jsonb_array_elements(before_lots) v
  LEFT JOIN inventory.stock_lots l ON l.id=(v->>'lotId')::uuid;
  IF invalid OR tracked>held.quantity OR EXISTS(
   SELECT FROM jsonb_array_elements(before_lots) v GROUP BY v->>'lotId' HAVING count(*)>1
  ) THEN RETURN NULL; END IF;
  IF r.removing=r.total THEN
   after_lots:='[]'::jsonb;
  ELSIF lot_count=0 THEN
   after_lots:='[]'::jsonb;
  ELSIF lot_count=1 AND tracked=held.quantity THEN
   after_lots:=jsonb_build_array(jsonb_build_object('lotId',before_lots->0->>'lotId',
    'quantity',held.quantity-r.removing));
  ELSE
   -- The checkout records lots per stock, not per item. A partial removal
   -- cannot identify which lot was missing without additional evidence.
   RETURN NULL;
  END IF;
  plan:=plan||jsonb_build_array(jsonb_build_object('stockId',r.stock_id,'before',held.quantity,
   'removed',r.removing,'lotsBefore',before_lots,'lotsAfter',after_lots));
 END LOOP;
 IF jsonb_array_length(plan)=0 THEN RETURN NULL; END IF;
 RETURN plan;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.order_item_removal_plan(target_order bigint,items bigint[]) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.apply_order_item_removal(target_order bigint, proposal uuid, items bigint[]) RETURNS boolean
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
 p commerce.order_item_removal_proposals%ROWTYPE;
 r record; held inventory.reservations%ROWTYPE; s inventory.stock%ROWTYPE;
 prior inventory.order_item_removal_adjustments%ROWTYPE;
 plan jsonb; entry jsonb;
BEGIN
 IF target_order IS NULL OR proposal IS NULL OR items IS NULL OR cardinality(items)=0
  OR items IS DISTINCT FROM ARRAY(SELECT DISTINCT x FROM unnest(items) x ORDER BY x)
  OR array_position(items,NULL) IS NOT NULL THEN RETURN false; END IF;
 -- Commerce holds this lock before calling any owner. Acquiring it here also
 -- makes a repeated owner call serialize with another transaction.
 PERFORM 1 FROM commerce.orders WHERE id=target_order FOR UPDATE;
 IF NOT FOUND THEN RETURN false; END IF;
 SELECT * INTO p FROM commerce.order_item_removal_proposals WHERE id=proposal AND order_id=target_order;
 IF NOT FOUND OR p.item_ids IS DISTINCT FROM items THEN RETURN false; END IF;
 SELECT * INTO prior FROM inventory.order_item_removal_adjustments WHERE proposal_id=proposal LIMIT 1;
 IF FOUND THEN RETURN prior.order_id=target_order AND prior.item_ids=items; END IF;
 IF (SELECT count(*) FROM commerce.effective_order_items WHERE order_id=target_order AND item_id=ANY(items))
   <>cardinality(items) THEN RETURN false; END IF;
 -- Measured quantities are stored in base units rather than line quantities.
 -- Their separate consent and reconciliation workflow is required.
 IF EXISTS(SELECT FROM commerce.order_measured_quantities WHERE order_id=target_order AND item_id=ANY(items))
 THEN RETURN false; END IF;
 plan:=inventory.order_item_removal_plan(target_order,items);
 IF plan IS NULL THEN RETURN false; END IF;
 -- All validation is complete before any write. Any later error aborts the
 -- enclosing Commerce transaction along with its other owner effects.
 FOR entry IN SELECT value FROM jsonb_array_elements(plan) LOOP
  INSERT INTO inventory.order_item_removal_adjustments
   (proposal_id,stock_id,order_id,item_ids,quantity_before,removed_quantity,lots_before,lots_after)
  VALUES(proposal,(entry->>'stockId')::uuid,target_order,items,(entry->>'before')::integer,
   (entry->>'removed')::integer,entry->'lotsBefore',entry->'lotsAfter');
  UPDATE inventory.reservation_lot_allocations SET lots=entry->'lotsAfter'
   WHERE order_id=target_order AND stock_id=(entry->>'stockId')::uuid;
  IF entry->'lotsBefore'=entry->'lotsAfter' THEN
   -- Fence physical counts even when the hold has no tracked lots.
   SELECT * INTO STRICT s FROM inventory.stock WHERE id=(entry->>'stockId')::uuid;
   INSERT INTO inventory.movements(stock_id,kind,origin,previous_unit,unit,available_before,available_after)
   VALUES(s.id,'recount','native',s.unit,s.unit,s.available_qty,s.available_qty);
  END IF;
  IF entry->>'before'=entry->>'removed' THEN
   UPDATE inventory.reservations SET state='removed',resolved_at=clock_timestamp()
    WHERE order_id=target_order AND stock_id=(entry->>'stockId')::uuid;
  ELSE
   UPDATE inventory.reservations SET quantity=(entry->>'before')::integer-(entry->>'removed')::integer
    WHERE order_id=target_order AND stock_id=(entry->>'stockId')::uuid;
  END IF;
 END LOOP;
 RETURN true;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.apply_order_item_removal(target_order bigint, proposal uuid, items bigint[]) FROM PUBLIC;
