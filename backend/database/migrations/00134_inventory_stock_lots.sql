-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION inventory.adjust_measured_stock_lot(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, target_lot uuid, expected integer, units integer, reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS(
  SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=$4) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.apply_stock_lot_adjustment(subject,target_store,target_offer,request_key,target_stock,target_lot,expected,units,reason);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.adjust_measured_stock_lot(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, target_lot uuid, expected integer, units integer, reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.adjust_measured_stock_lot(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, target_lot uuid, expected integer, units integer, reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.adjust_stock_lot(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, target_lot uuid, expected integer, units integer, reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.apply_stock_lot_adjustment(subject,target_store,target_offer,request_key,target_stock,target_lot,expected,units,reason);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.adjust_stock_lot(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, target_lot uuid, expected integer, units integer, reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.adjust_stock_lot(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, target_lot uuid, expected integer, units integer, reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.apply_stock_lot_adjustment(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, target_lot uuid, expected integer, units integer, reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; s inventory.stock%ROWTYPE; b inventory.stock_lot_balances%ROWTYPE;
 prior inventory.stock_lot_adjustments%ROWTYPE; l inventory.stock_lots%ROWTYPE; root uuid; result jsonb;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000' OR target_stock IS NULL OR target_lot IS NULL OR
 expected IS NULL OR units IS NULL OR units<1 OR expected<units OR reason IS NULL OR
 reason NOT IN ('expired','damaged','count_difference') THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.lot-adjustment:'||request_key::text,0));
 SELECT stock_id INTO root FROM catalog.store_items WHERE store_id=target_store AND id=target_offer;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO s FROM inventory.stock WHERE id=target_stock AND (id=root OR parent_stock_id=root) FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO prior FROM inventory.stock_lot_adjustments WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.actor_id,prior.stock_id,prior.lot_id,prior.expected_quantity,prior.quantity,prior.reason)
   =(actor,target_stock,target_lot,expected,units,reason) AND (prior.result->>'storeId')::bigint=target_store
   AND (prior.result->>'itemId')::bigint=target_offer THEN RETURN prior.result; END IF;
  RETURN '409'::jsonb;
 END IF;
 SELECT * INTO l FROM inventory.stock_lots WHERE id=target_lot AND root_stock_id=root;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO b FROM inventory.stock_lot_balances WHERE stock_id=target_stock AND lot_id=target_lot FOR UPDATE;
 IF NOT FOUND OR b.quantity<>expected OR s.available_qty<units OR s.unit<>l.unit OR
  (reason='expired' AND (l.expires_on IS NULL OR l.expires_on>=timezone('Asia/Aden',clock_timestamp())::date)) OR
  EXISTS(SELECT FROM catalog.store_items WHERE stock_id=root AND revision=9223372036854775807)
 THEN RETURN '409'::jsonb; END IF;
 UPDATE inventory.stock_lot_balances SET quantity=quantity-units WHERE stock_id=target_stock AND lot_id=target_lot;
 UPDATE inventory.stock SET available_qty=s.available_qty-units WHERE id=target_stock;
 INSERT INTO inventory.movements(stock_id,kind,origin,previous_unit,unit,available_before,available_after)
 VALUES(target_stock,'recount','native',s.unit,s.unit,s.available_qty,s.available_qty-units);
 PERFORM catalog.bump_stock_offer_revisions(root);
 result:=jsonb_build_object('requestId',request_key,'storeId',target_store,'itemId',target_offer,'stockId',target_stock,'lotId',target_lot,
  'quantity',units,'remaining',expected-units,'reason',reason);
 INSERT INTO inventory.stock_lot_adjustments VALUES(request_key,actor,target_stock,target_lot,expected,units,reason,result,clock_timestamp());
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.apply_stock_lot_adjustment(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, target_lot uuid, expected integer, units integer, reason text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.has_expired_order_lots(target_order bigint) RETURNS boolean
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT EXISTS (
  SELECT FROM inventory.reservations r
  JOIN inventory.reservation_lot_allocations a USING(order_id,stock_id)
  CROSS JOIN LATERAL jsonb_array_elements(a.lots) e
  JOIN inventory.stock_lots l ON l.id=(e->>'lotId')::uuid
  WHERE r.order_id=target_order AND r.state='held'
   AND l.expires_on<timezone('Asia/Aden',clock_timestamp())::date
 );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.has_expired_order_lots(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_stock_lot_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) RETURNS jsonb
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
  'unit',l.unit,'quantity',b.quantity) ORDER BY b.id DESC)
  FROM (SELECT x.* FROM inventory.stock_lot_balances x JOIN inventory.stock_lots y ON y.id=x.lot_id
   WHERE y.root_stock_id=root AND x.quantity>0 AND (before_id IS NULL OR x.id<before_id)
   ORDER BY x.id DESC LIMIT 100) b
  JOIN inventory.stock_lots l ON l.id=b.lot_id JOIN inventory.stock s ON s.id=b.stock_id),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.owner_stock_lot_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_stock_lot_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.put_stock_lots(stock uuid, lots jsonb) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE entry jsonb;
BEGIN
 FOR entry IN SELECT value FROM jsonb_array_elements(lots) LOOP
  INSERT INTO inventory.stock_lot_balances(stock_id,lot_id,quantity)
  VALUES(stock,(entry->>'lotId')::uuid,(entry->>'quantity')::integer)
  ON CONFLICT(stock_id,lot_id) DO UPDATE SET quantity=inventory.stock_lot_balances.quantity+excluded.quantity;
 END LOOP;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.put_stock_lots(stock uuid, lots jsonb) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_measured_lot(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, units integer, delivery_reference text, code text, expiry date) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE prior inventory.measured_receipt_lots%ROWTYPE; result jsonb; receipt inventory.stock_receipts%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR code IS NULL OR char_length(code) NOT BETWEEN 1 AND 80 OR code<>btrim(code) OR code ~ '[[:cntrl:]]'
  OR (expiry IS NOT NULL AND expiry NOT BETWEEN DATE '1900-01-01' AND DATE '2090-12-31')
 THEN RETURN '400'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
   WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=$4 AND i.stock_id=target_stock)
 THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.receipt:'||request_key::text,0));
 IF EXISTS(SELECT FROM inventory.purchase_order_receipts WHERE receipt_id=request_key) THEN RETURN '409'::jsonb; END IF;
 SELECT * INTO prior FROM inventory.measured_receipt_lots WHERE receipt_id=request_key;
 IF FOUND THEN
  IF (prior.store_id,prior.stock_id,prior.lot_code,prior.expires_on)
    IS DISTINCT FROM (target_store,target_stock,code,expiry) THEN RETURN '409'::jsonb; END IF;
 ELSE
  IF EXISTS(SELECT FROM inventory.stock_receipts WHERE request_id=request_key)
    OR (expiry IS NOT NULL AND expiry<timezone('Asia/Aden',clock_timestamp())::date)
  THEN RETURN '409'::jsonb; END IF;
 END IF;
 PERFORM 1 FROM inventory.stock WHERE id=target_stock FOR UPDATE;
 IF EXISTS(SELECT FROM inventory.stock_lots l WHERE l.root_stock_id=target_stock
   AND l.code=receive_measured_lot.code AND l.expires_on IS DISTINCT FROM expiry)
 THEN RETURN '409'::jsonb; END IF;
 result:=inventory.apply_stock_receipt(subject,target_store,target_offer,request_key,target_stock,units,delivery_reference);
 IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN RETURN result; END IF;
 IF prior.receipt_id IS NULL THEN
  INSERT INTO inventory.measured_receipt_lots VALUES(request_key,target_store,target_stock,code,expiry) RETURNING * INTO prior;
 END IF;
 SELECT * INTO STRICT receipt FROM inventory.stock_receipts WHERE request_id=request_key;
 RETURN jsonb_build_object('receipt',result,'lot',jsonb_build_object('requestId',request_key,
  'stockId',target_stock,'code',prior.lot_code,'expiresOn',to_char(prior.expires_on,'YYYY-MM-DD'),
  'quantity',receipt.quantity,'unit',result->>'unit'));
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_measured_lot(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, units integer, delivery_reference text, code text, expiry date) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.receive_measured_lot(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, units integer, delivery_reference text, code text, expiry date) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.record_received_lot() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE r inventory.stock_receipts%ROWTYPE; l uuid; stock_unit text; location uuid;
BEGIN
 SELECT * INTO STRICT r FROM inventory.stock_receipts WHERE request_id=NEW.receipt_id;
 SELECT unit INTO STRICT stock_unit FROM inventory.stock WHERE id=NEW.stock_id;
 location:=coalesce((r.receipt->>'locationStockId')::uuid,NEW.stock_id);
 INSERT INTO inventory.stock_lots(root_stock_id,code,expires_on,unit)
 VALUES(NEW.stock_id,NEW.lot_code,NEW.expires_on,stock_unit)
 ON CONFLICT(root_stock_id,code,unit) DO NOTHING;
 SELECT id INTO STRICT l FROM inventory.stock_lots
 WHERE root_stock_id=NEW.stock_id AND code=NEW.lot_code AND unit=stock_unit AND expires_on IS NOT DISTINCT FROM NEW.expires_on;
 PERFORM inventory.put_stock_lots(location,jsonb_build_array(jsonb_build_object('lotId',l,'quantity',r.quantity)));
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.record_received_lot() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.replace_expired_order_lots(target_order bigint, expected bigint, actor bigint) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE r record; e record; old_lots jsonb; kept jsonb; expired jsonb; replacement jsonb;
 units integer; found_units bigint; audit jsonb:='[]'::jsonb; root uuid; today date;
BEGIN
 -- Lock root stock before location stock, matching order resolution.
 PERFORM s.id FROM inventory.stock s WHERE s.id IN (
  SELECT x.catalog_stock_id FROM inventory.reservations h JOIN inventory.stock x ON x.id=h.stock_id
  WHERE h.order_id=target_order AND h.state='held'
 ) ORDER BY s.id FOR UPDATE;
 PERFORM s.id FROM inventory.stock s WHERE s.id IN (
  SELECT stock_id FROM inventory.reservations WHERE order_id=target_order AND state='held'
 ) ORDER BY s.id FOR UPDATE;
 today:=timezone('Asia/Aden',clock_timestamp())::date;
 FOR r IN SELECT h.stock_id,h.unit,h.quantity,s.available_qty,s.catalog_stock_id
  FROM inventory.reservations h JOIN inventory.stock s ON s.id=h.stock_id
  WHERE h.order_id=target_order AND h.state='held' ORDER BY h.stock_id FOR UPDATE OF h
 LOOP
  SELECT a.lots INTO old_lots FROM inventory.reservation_lot_allocations a
   WHERE a.order_id=target_order AND a.stock_id=r.stock_id FOR UPDATE;
  IF NOT FOUND THEN CONTINUE; END IF;
  SELECT coalesce(jsonb_agg(v ORDER BY n) FILTER (WHERE NOT is_expired),'[]'::jsonb),
         coalesce(jsonb_agg(v ORDER BY n) FILTER (WHERE is_expired),'[]'::jsonb)
  INTO kept,expired FROM (
   SELECT v,n,coalesce(l.expires_on<today,false) AS is_expired
   FROM jsonb_array_elements(old_lots) WITH ORDINALITY x(v,n)
   JOIN inventory.stock_lots l ON l.id=(v->>'lotId')::uuid
  ) entries;
  SELECT coalesce(sum((v->>'quantity')::integer),0)::integer INTO units FROM jsonb_array_elements(expired) v;
  IF units=0 THEN CONTINUE; END IF;
  IF EXISTS (SELECT FROM jsonb_array_elements(old_lots) v
    LEFT JOIN inventory.stock_lots l ON l.id=(v->>'lotId')::uuid
    WHERE l.id IS NULL OR l.root_stock_id<>r.catalog_stock_id OR l.unit<>r.unit
      OR (v->>'quantity')::integer<1) OR
     (SELECT coalesce(sum((v->>'quantity')::integer),0) FROM jsonb_array_elements(old_lots) v)>r.quantity
  THEN RAISE EXCEPTION 'Invalid held lot allocation' USING ERRCODE='40001'; END IF;
  replacement:=inventory.take_stock_lots(r.stock_id,units,r.available_qty,false);
  SELECT coalesce(sum((v->>'quantity')::integer),0) INTO found_units FROM jsonb_array_elements(replacement) v;
  IF found_units<>units THEN RAISE EXCEPTION 'Insufficient tracked replacement' USING ERRCODE='40001'; END IF;
  PERFORM inventory.put_stock_lots(r.stock_id,expired);
  -- Merge repeated lot IDs so later review and release retain exact quantities.
  SELECT jsonb_agg(jsonb_build_object('lotId',lot_id,'quantity',qty) ORDER BY lot_id) INTO kept
  FROM (SELECT (v->>'lotId')::uuid AS lot_id,sum((v->>'quantity')::integer)::integer AS qty
   FROM jsonb_array_elements(kept||replacement) v GROUP BY 1) merged;
  UPDATE inventory.reservation_lot_allocations SET lots=kept
   WHERE order_id=target_order AND stock_id=r.stock_id;
  audit:=audit||jsonb_build_array(jsonb_build_object('stockId',r.stock_id,'before',old_lots,'after',kept));
 END LOOP;
 IF jsonb_array_length(audit)=0 THEN RETURN false; END IF;
 FOR root IN SELECT DISTINCT s.catalog_stock_id FROM jsonb_array_elements(audit) a
  JOIN inventory.stock s ON s.id=(a->>'stockId')::uuid ORDER BY s.catalog_stock_id
 LOOP
  IF EXISTS(SELECT FROM catalog.store_items WHERE stock_id=root AND revision=9223372036854775807)
  THEN RAISE EXCEPTION 'Offer revision exhausted' USING ERRCODE='40001'; END IF;
  PERFORM catalog.bump_stock_offer_revisions(root);
 END LOOP;
 INSERT INTO inventory.expired_hold_replacements(order_id,expected_revision,actor_id,allocations)
 VALUES(target_order,expected,actor,audit);
 RETURN true;
EXCEPTION WHEN serialization_failure THEN
 -- The exception block rolls back every lot change in this attempt.
 RETURN false;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.replace_expired_order_lots(target_order bigint, expected bigint, actor bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.saleable_lot_qty(stock uuid, available integer) RETURNS integer
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT (available-coalesce((SELECT sum(b.quantity::bigint) FROM inventory.stock_lot_balances b
  JOIN inventory.stock_lots l ON l.id=b.lot_id WHERE b.stock_id=stock
  AND l.expires_on<timezone('Asia/Aden',statement_timestamp())::date),0))::integer;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.saleable_lot_qty(stock uuid, available integer) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.take_stock_lots(stock uuid, units integer, original integer, allow_expired boolean) RETURNS jsonb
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
   AND (allow_expired OR l.expires_on IS NULL OR l.expires_on>=today)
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
CREATE FUNCTION inventory.check_lot_recount() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE tracked bigint;
BEGIN
 IF NEW.kind NOT IN ('recount','unit_recount') THEN RETURN NEW; END IF;
 SELECT coalesce(sum(quantity::bigint),0) INTO tracked FROM inventory.stock_lot_balances WHERE stock_id=NEW.stock_id;
 IF tracked>NEW.available_after OR (NEW.kind='unit_recount' AND tracked>0) THEN
  RAISE EXCEPTION 'reconcile recorded lots before changing this stock' USING ERRCODE='40001';
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.check_lot_recount() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.has_counted_lots(stock uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT EXISTS(SELECT FROM inventory.stock_lot_balances WHERE stock_id=stock AND quantity>0)
 OR EXISTS(SELECT FROM inventory.reservations r JOIN inventory.reservation_lot_allocations a USING(order_id,stock_id)
  WHERE r.stock_id=stock AND r.state='held' AND jsonb_array_length(a.lots)>0);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.has_counted_lots(stock uuid) FROM PUBLIC;
