-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_shipment_expiry_review(subject uuid, target_store bigint, target_offer bigint, shipment uuid, after_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE lots jsonb; next_id uuid;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS(
  SELECT FROM inventory.stock_shipments s WHERE s.id=shipment AND s.store_id=target_store AND s.offer_id=target_offer
 ) THEN RETURN '404'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('lotId',id,'code',code,'unit',unit,
  'expiresOn',to_char(expires_on,'YYYY-MM-DD'),'quantity',quantity) ORDER BY id),'[]'::jsonb)
 INTO lots FROM (
  SELECT l.id,l.code,l.unit,l.expires_on,b.quantity FROM inventory.shipment_lot_balances b
  JOIN inventory.stock_lots l ON l.id=b.lot_id
  WHERE b.shipment_id=shipment AND b.quantity>0
   AND l.expires_on<timezone('Asia/Aden',statement_timestamp())::date
   AND (after_id IS NULL OR l.id>after_id)
  ORDER BY l.id LIMIT 101
 ) page;
 IF jsonb_array_length(lots)>100 THEN
  lots:=lots-100;
  next_id:=(lots->99->>'lotId')::uuid;
 END IF;
 RETURN jsonb_build_object('shipmentId',shipment,'lots',lots,'next',next_id);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.owner_shipment_expiry_review(subject uuid, target_store bigint, target_offer bigint, shipment uuid, after_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_shipment_expiry_review(subject uuid, target_store bigint, target_offer bigint, shipment uuid, after_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_shipment_lot_page(subject uuid, target_store bigint, target_offer bigint, shipment uuid, after_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE lots jsonb; next_id uuid; loose bigint;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS(
  SELECT FROM inventory.stock_shipments WHERE id=shipment AND store_id=target_store AND offer_id=target_offer
 ) THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM inventory.stock_shipments WHERE id=shipment FOR SHARE;
 SELECT p.quantity::bigint-p.received-p.returned-p.lost-coalesce((
  SELECT sum(b.quantity::bigint) FROM inventory.shipment_lot_balances b WHERE b.shipment_id=p.id),0)
 INTO loose FROM inventory.stock_shipments p WHERE p.id=shipment;
 IF loose<0 THEN RAISE EXCEPTION 'Inconsistent shipment lot balance'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('lotId',id,'code',code,'unit',unit,
  'expiresOn',to_char(expires_on,'YYYY-MM-DD'),'quantity',quantity) ORDER BY id),'[]'::jsonb)
 INTO lots FROM (
  SELECT l.id,l.code,l.unit,l.expires_on,b.quantity FROM inventory.shipment_lot_balances b
  JOIN inventory.stock_lots l ON l.id=b.lot_id WHERE b.shipment_id=shipment AND b.quantity>0
   AND (after_id IS NULL OR l.id>after_id) ORDER BY l.id LIMIT 101
 ) page;
 IF jsonb_array_length(lots)>100 THEN lots:=lots-100; next_id:=(lots->99->>'lotId')::uuid; END IF;
 RETURN jsonb_build_object('shipmentId',shipment,'lots',lots,'untracked',loose,'next',next_id);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.owner_shipment_lot_page(subject uuid, target_store bigint, target_offer bigint, shipment uuid, after_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_shipment_lot_page(subject uuid, target_store bigint, target_offer bigint, shipment uuid, after_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.shipment_events(subject uuid, target_store bigint, target_offer bigint, shipment uuid, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE boundary inventory.stock_shipment_events%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS
 (SELECT FROM inventory.stock_shipments WHERE id=shipment AND store_id=target_store AND offer_id=target_offer)
 THEN RETURN '404'::jsonb; END IF;
 IF before_id IS NOT NULL THEN
  SELECT * INTO boundary FROM inventory.stock_shipment_events WHERE request_id=before_id AND shipment_id=shipment;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 END IF;
 RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('requestId',e.request_id,'action',e.intent->>'action',
  'quantity',(e.intent->>'units')::integer,'reference',e.intent->>'reference','recordedAt',e.recorded_at)
  || CASE WHEN e.intent ? 'lotId' THEN jsonb_build_object('lotId',e.intent->'lotId')
          WHEN e.intent ? 'untracked' THEN jsonb_build_object('untracked',true) ELSE '{}'::jsonb END
  ORDER BY e.recorded_at DESC,e.request_id DESC) FROM (
   SELECT * FROM inventory.stock_shipment_events WHERE shipment_id=shipment
    AND (before_id IS NULL OR (recorded_at,request_id)<(boundary.recorded_at,boundary.request_id))
   ORDER BY recorded_at DESC,request_id DESC LIMIT 100) e),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.shipment_events(subject uuid, target_store bigint, target_offer bigint, shipment uuid, before_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.shipment_events(subject uuid, target_store bigint, target_offer bigint, shipment uuid, before_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.shipment_json(s inventory.stock_shipments) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',s.id,'storeId',s.store_id,'itemId',s.offer_id,'stockId',s.stock_id,
 'branchId',s.branch_id,'unit',s.unit,'reference',s.reference,'quantity',s.quantity,
 'received',s.received,'returned',s.returned,'lost',s.lost);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.shipment_json(s inventory.stock_shipments) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.shipment_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE boundary inventory.stock_shipments%ROWTYPE; result jsonb;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS
 (SELECT FROM catalog.store_items WHERE id=target_offer AND store_id=target_store) THEN RETURN '404'::jsonb; END IF;
 IF before_id IS NOT NULL THEN
  SELECT * INTO boundary FROM inventory.stock_shipments WHERE id=before_id AND store_id=target_store AND offer_id=target_offer;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 END IF;
 SELECT coalesce(jsonb_agg(inventory.shipment_json(p::inventory.stock_shipments) ORDER BY p.created_at DESC,p.id DESC),'[]'::jsonb) INTO result
 FROM (SELECT * FROM inventory.stock_shipments s WHERE s.store_id=target_store AND s.offer_id=target_offer
  AND (before_id IS NULL OR (s.created_at,s.id)<(boundary.created_at,boundary.id))
  ORDER BY s.created_at DESC,s.id DESC LIMIT 100) p;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.shipment_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.shipment_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.shipment_stock_lots() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE s inventory.stock_shipments%ROWTYPE; action text; units integer; original integer;
 lots jsonb; entry jsonb; balance record; remaining integer; take integer; destination uuid;
BEGIN
 SELECT * INTO STRICT s FROM inventory.stock_shipments WHERE id=NEW.shipment_id;
 action:=NEW.intent->>'action'; units:=(NEW.intent->>'units')::integer;
 IF action='dispatch' THEN
  SELECT available_qty INTO STRICT original FROM inventory.stock WHERE id=s.stock_id;
  lots:=inventory.take_stock_lots(s.stock_id,units,original+units,true);
  FOR entry IN SELECT value FROM jsonb_array_elements(lots) LOOP
   INSERT INTO inventory.shipment_lot_balances VALUES(s.id,(entry->>'lotId')::uuid,(entry->>'quantity')::integer);
  END LOOP;
 ELSE
  IF action='return' THEN destination:=s.stock_id;
  ELSIF action='receive' THEN
   SELECT id INTO STRICT destination FROM inventory.stock WHERE parent_stock_id=s.stock_id AND branch_id=s.branch_id;
  END IF;
  remaining:=units; lots:='[]'::jsonb;
  IF coalesce((NEW.intent->>'untracked')::boolean,false) THEN RETURN NEW; END IF;
  FOR balance IN SELECT b.lot_id,b.quantity FROM inventory.shipment_lot_balances b
   JOIN inventory.stock_lots l ON l.id=b.lot_id WHERE b.shipment_id=s.id AND b.quantity>0
    AND (NOT (NEW.intent ? 'lotId') OR b.lot_id=(NEW.intent->>'lotId')::uuid)
   ORDER BY l.expires_on ASC NULLS LAST,l.id
  LOOP
   EXIT WHEN remaining=0;
   take:=least(remaining,balance.quantity);
   UPDATE inventory.shipment_lot_balances SET quantity=quantity-take
    WHERE shipment_id=s.id AND lot_id=balance.lot_id;
   lots:=lots||jsonb_build_array(jsonb_build_object('lotId',balance.lot_id,'quantity',take));
   remaining:=remaining-take;
  END LOOP;
  IF destination IS NOT NULL THEN PERFORM inventory.put_stock_lots(destination,lots); END IF;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.shipment_stock_lots() FROM PUBLIC;
