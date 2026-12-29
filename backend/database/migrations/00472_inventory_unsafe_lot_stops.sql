-- +goose Up
-- A confirmed unsafe batch remains traceable across locations and unit changes.
CREATE TABLE inventory.unsafe_lot_stops (
 root_stock_id uuid NOT NULL REFERENCES inventory.stock(id),
 code text NOT NULL,
 lot_id uuid NOT NULL REFERENCES inventory.stock_lots(id),
 request_id uuid NOT NULL UNIQUE,
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 item_id bigint NOT NULL REFERENCES catalog.store_items(id),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 reason text NOT NULL CHECK(char_length(reason) BETWEEN 1 AND 240 AND reason=btrim(reason) AND reason !~ '[[:cntrl:]]'),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(root_stock_id,code)
);

-- Preserve the existing assembly trace as indexed lot-to-lot relationships.
CREATE TABLE inventory.bundle_lot_inputs (
 output_lot_id uuid NOT NULL REFERENCES inventory.stock_lots(id),
 input_lot_id uuid NOT NULL REFERENCES inventory.stock_lots(id),
 PRIMARY KEY(output_lot_id,input_lot_id), CHECK(output_lot_id<>input_lot_id)
);
CREATE INDEX bundle_lot_inputs_reverse ON inventory.bundle_lot_inputs(input_lot_id,output_lot_id);
INSERT INTO inventory.bundle_lot_inputs(output_lot_id,input_lot_id)
 SELECT DISTINCT (a.result#>>'{lotTrace,output,lotId}')::uuid,(i->>'lotId')::uuid
 FROM inventory.bundle_assemblies a CROSS JOIN LATERAL jsonb_array_elements(a.result#>'{lotTrace,inputs}') i
 WHERE a.result ? 'lotTrace';

-- +goose StatementBegin
CREATE FUNCTION inventory.capture_bundle_lot_inputs() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF NEW.result ? 'lotTrace' AND NOT (OLD.result ? 'lotTrace') THEN
  INSERT INTO inventory.bundle_lot_inputs(output_lot_id,input_lot_id)
   SELECT (NEW.result#>>'{lotTrace,output,lotId}')::uuid,(i->>'lotId')::uuid
   FROM jsonb_array_elements(NEW.result#>'{lotTrace,inputs}') i GROUP BY 2;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.capture_bundle_lot_inputs() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.lot_is_stopped(target_lot uuid) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 WITH RECURSIVE ancestors(id) AS (
  SELECT target_lot UNION
  SELECT b.input_lot_id FROM inventory.bundle_lot_inputs b JOIN ancestors a ON a.id=b.output_lot_id
 )
 SELECT EXISTS(SELECT FROM ancestors a JOIN inventory.stock_lots l ON l.id=a.id
  JOIN inventory.unsafe_lot_stops h ON h.root_stock_id=l.root_stock_id AND h.code=l.code);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.lot_is_stopped(target_lot uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.stop_unsafe_lot(subject uuid,target_store bigint,target_offer bigint,request_key uuid,target_lot uuid,reason text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; root uuid; affected uuid; lot inventory.stock_lots%ROWTYPE; prior inventory.unsafe_lot_stops%ROWTYPE;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR target_lot IS NULL
  OR reason IS NULL OR char_length(reason) NOT BETWEEN 1 AND 240 OR reason<>btrim(reason) OR reason ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.unsafe-lot:'||request_key::text,0));
 SELECT stock_id INTO root FROM catalog.store_items WHERE store_id=target_store AND id=target_offer;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 -- Assembly locks all its roots in UUID order. Lock the Store's roots in the
 -- same order so new derived lots cannot appear during the stop.
 PERFORM s.id FROM inventory.stock s WHERE s.id IN
  (SELECT stock_id FROM catalog.store_items WHERE store_id=target_store)
  ORDER BY s.id FOR UPDATE;
 PERFORM 1 FROM inventory.stock WHERE id=root;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO lot FROM inventory.stock_lots WHERE id=target_lot AND root_stock_id=root;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO prior FROM inventory.unsafe_lot_stops
 WHERE request_id=request_key OR (root_stock_id=root AND code=lot.code);
 IF FOUND THEN
  IF (prior.request_id,prior.store_id,prior.item_id,prior.root_stock_id,prior.lot_id,prior.actor_id,prior.reason)
    IS DISTINCT FROM (request_key,target_store,target_offer,root,target_lot,actor,reason) THEN RETURN '409'::jsonb; END IF;
 ELSE
  IF EXISTS(SELECT FROM catalog.store_items WHERE store_id=target_store AND revision=9223372036854775807)
  THEN RETURN '409'::jsonb; END IF;
  INSERT INTO inventory.unsafe_lot_stops(root_stock_id,code,lot_id,request_id,store_id,item_id,actor_id,reason)
   VALUES(root,lot.code,target_lot,request_key,target_store,target_offer,actor,reason) RETURNING * INTO prior;
  FOR affected IN WITH RECURSIVE stopped(id) AS (
    SELECT id FROM inventory.stock_lots WHERE root_stock_id=root AND code=lot.code
    UNION SELECT b.output_lot_id FROM inventory.bundle_lot_inputs b JOIN stopped x ON x.id=b.input_lot_id
   ) SELECT DISTINCT l.root_stock_id FROM stopped x JOIN inventory.stock_lots l ON l.id=x.id
   JOIN catalog.store_items i ON i.stock_id=l.root_stock_id AND i.store_id=target_store
   ORDER BY l.root_stock_id
  LOOP PERFORM catalog.bump_stock_offer_revisions(affected); END LOOP;
 END IF;
 RETURN jsonb_build_object('requestId',prior.request_id,'storeId',target_store,'itemId',target_offer,
  'lotId',prior.lot_id,'reason',prior.reason);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.stop_unsafe_lot(subject uuid,target_store bigint,target_offer bigint,request_key uuid,target_lot uuid,reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.stop_unsafe_lot(subject uuid,target_store bigint,target_offer bigint,request_key uuid,target_lot uuid,reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.saleable_lot_qty(stock uuid, available integer) RETURNS integer
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT (available-coalesce((SELECT sum(b.quantity::bigint) FROM inventory.stock_lot_balances b
 JOIN inventory.stock_lots l ON l.id=b.lot_id WHERE b.stock_id=stock
 AND (l.expires_on<timezone('Asia/Aden',statement_timestamp())::date
      OR inventory.lot_is_stopped(l.id))),0))::integer;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.saleable_lot_qty(stock uuid, available integer) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.take_stock_lots(stock uuid, units integer, original integer, allow_expired boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE entry record; tracked bigint; untracked bigint; remaining integer:=units; take integer; result jsonb:='[]'::jsonb; today date:=timezone('Asia/Aden',clock_timestamp())::date;
BEGIN
 SELECT coalesce(sum(b.quantity::bigint),0) INTO tracked FROM inventory.stock_lot_balances b WHERE b.stock_id=stock;
 IF units<1 OR original<0 OR tracked>original THEN RAISE EXCEPTION 'inconsistent lot balance' USING ERRCODE='40001'; END IF;
 untracked:=original-tracked;
 FOR entry IN SELECT b.lot_id,b.quantity,l.expires_on FROM inventory.stock_lot_balances b
  JOIN inventory.stock_lots l ON l.id=b.lot_id WHERE b.stock_id=stock AND b.quantity>0
   AND (allow_expired OR ((l.expires_on IS NULL OR l.expires_on>=today)
    AND NOT inventory.lot_is_stopped(l.id)))
  ORDER BY coalesce(l.expires_on<today,false),l.expires_on ASC NULLS LAST,l.id
 LOOP
  EXIT WHEN remaining=0;
  -- Untracked stock is saleable under the existing stock model. Use it
  -- before moving expired lots, while retaining tracked FEFO priority.
  IF entry.expires_on<today AND untracked>0 THEN
   remaining:=greatest(0,remaining-untracked);
   untracked:=0;
   EXIT WHEN remaining=0;
  END IF;
  take:=least(remaining,entry.quantity);
  UPDATE inventory.stock_lot_balances SET quantity=quantity-take WHERE stock_id=stock AND lot_id=entry.lot_id;
  result:=result||jsonb_build_array(jsonb_build_object('lotId',entry.lot_id,'quantity',take));
  remaining:=remaining-take;
 END LOOP;
 IF remaining>untracked THEN RAISE EXCEPTION 'insufficient eligible stock' USING ERRCODE='40001'; END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.take_stock_lots(stock uuid, units integer, original integer, allow_expired boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.guard_unsafe_order_lots(target_order bigint) RETURNS void
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 -- Match checkout and stock resolution: roots first, then locations, sorted.
 PERFORM s.id FROM inventory.stock s WHERE s.id IN (
  SELECT x.catalog_stock_id FROM inventory.reservations r JOIN inventory.stock x ON x.id=r.stock_id
  WHERE r.order_id=target_order AND r.state='held') ORDER BY s.id FOR UPDATE;
 PERFORM s.id FROM inventory.stock s WHERE s.id IN (
  SELECT stock_id FROM inventory.reservations WHERE order_id=target_order AND state='held'
 ) ORDER BY s.id FOR UPDATE;
 IF EXISTS(SELECT FROM inventory.reservations r
  JOIN inventory.reservation_lot_allocations a USING(order_id,stock_id)
  CROSS JOIN LATERAL jsonb_array_elements(a.lots) e
  JOIN inventory.stock_lots l ON l.id=(e->>'lotId')::uuid
  WHERE inventory.lot_is_stopped(l.id) AND r.order_id=target_order AND r.state='held' AND (e->>'quantity')::integer>0)
 THEN RAISE EXCEPTION 'Order contains a stopped lot' USING ERRCODE='40001'; END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.guard_unsafe_order_lots(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.guard_unsafe_order_transition() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF NEW.status IS DISTINCT FROM OLD.status AND NEW.status IN ('accepted','ready','completed')
 THEN PERFORM inventory.guard_unsafe_order_lots(NEW.id); END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.guard_unsafe_order_transition() FROM PUBLIC;


-- +goose StatementBegin
CREATE FUNCTION inventory.guard_unsafe_delivery_pickup() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF NEW.stage='picked_up' AND OLD.stage IS DISTINCT FROM NEW.stage
 THEN PERFORM inventory.guard_unsafe_order_lots(NEW.order_id); END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.guard_unsafe_delivery_pickup() FROM PUBLIC;


-- +goose StatementBegin
CREATE FUNCTION inventory.guard_unsafe_reservation_consumption() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF OLD.state='held' AND NEW.state='consumed'
 THEN PERFORM inventory.guard_unsafe_order_lots(NEW.order_id); END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.guard_unsafe_reservation_consumption() FROM PUBLIC;


-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.owner_stock_lot_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE root uuid;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT stock_id INTO root FROM catalog.store_items WHERE store_id=target_store AND id=target_offer;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF before_id IS NOT NULL AND NOT EXISTS(SELECT FROM inventory.stock_lot_balances b
  JOIN inventory.stock_lots l ON l.id=b.lot_id WHERE b.id=before_id AND l.root_stock_id=root)
 THEN RETURN '404'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('id',b.id,'lotId',l.id,'stockId',b.stock_id,
  'branchId',s.branch_id,'code',l.code,'expiresOn',to_char(l.expires_on,'YYYY-MM-DD'),
  'unit',l.unit,'quantity',b.quantity,'stopped',inventory.lot_is_stopped(l.id)) ORDER BY b.id DESC)
  FROM (SELECT x.* FROM inventory.stock_lot_balances x JOIN inventory.stock_lots y ON y.id=x.lot_id
   WHERE y.root_stock_id=root AND (before_id IS NULL OR x.id<before_id)
   ORDER BY x.id DESC LIMIT 100) b
  JOIN inventory.stock_lots l ON l.id=b.lot_id JOIN inventory.stock s ON s.id=b.stock_id),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.owner_stock_lot_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_stock_lot_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.owner_order_stock_review(subject uuid, target_store bigint, target_order bigint, after_id uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE lots jsonb; next_id uuid;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS (
  SELECT FROM commerce.orders o WHERE o.id=target_order AND o.store_id=target_store
 ) THEN RETURN '404'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('lotId',id,'code',code,'unit',unit,
  'expiresOn',to_char(expires_on,'YYYY-MM-DD'),'quantity',quantity,'stopped',stopped) ORDER BY id),'[]'::jsonb)
 INTO lots FROM (
  SELECT l.id,l.code,l.unit,l.expires_on,sum((entry->>'quantity')::bigint) AS quantity,
   inventory.lot_is_stopped(l.id) AS stopped FROM inventory.reservations r
  JOIN inventory.reservation_lot_allocations a ON a.order_id=r.order_id AND a.stock_id=r.stock_id
  CROSS JOIN LATERAL jsonb_array_elements(a.lots) entry
  JOIN inventory.stock_lots l ON l.id=(entry->>'lotId')::uuid
  WHERE r.order_id=target_order AND r.state='held'
    AND (entry->>'quantity')::integer>0
    AND (l.expires_on<timezone('Asia/Aden',statement_timestamp())::date OR
      inventory.lot_is_stopped(l.id))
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
