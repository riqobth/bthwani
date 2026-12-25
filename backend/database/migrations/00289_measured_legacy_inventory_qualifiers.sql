-- +goose Up
-- Migration 287 renamed these implementations while retaining their guarded public entry points.
-- PL/pgSQL implicitly labels its outer parameter block with the function name: update
-- the three qualified parameter references without restoring direct runtime access.

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.create_supplier_purchase_legacy(subject uuid,target_store bigint,target_offer bigint,request_key uuid,
 supplier uuid,supplier_name text,units integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; s inventory.suppliers%ROWTYPE; p inventory.purchase_orders%ROWTYPE; result jsonb;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.purchase:'||request_key::text,0));
 SELECT * INTO p FROM inventory.purchase_orders WHERE request_id=request_key;
 IF FOUND THEN
  IF (p.actor_id,p.store_id,p.offer_id,p.supplier_id,p.supplier,p.quantity)
   IS DISTINCT FROM (actor,target_store,target_offer,supplier,supplier_name,units) THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('id',p.id,'requestId',p.request_id,'storeId',p.store_id,'itemId',p.offer_id,
   'stockId',p.stock_id,'supplier',p.supplier,'quantity',p.quantity,'unit',p.unit,'supplierId',p.supplier_id);
 END IF;
 SELECT * INTO s FROM inventory.suppliers WHERE id=supplier AND store_id=target_store FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF NOT s.active OR s.name IS DISTINCT FROM supplier_name THEN RETURN '409'::jsonb; END IF;
 result:=inventory.create_purchase_order(subject,target_store,target_offer,request_key,supplier_name,units);
 IF jsonb_typeof(result)<>'object' THEN RETURN result; END IF;
 UPDATE inventory.purchase_orders SET supplier_id=create_supplier_purchase_legacy.supplier WHERE request_id=create_supplier_purchase_legacy.request_key;
 RETURN result||jsonb_build_object('supplierId',supplier);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.record_stock_shipment_lot_legacy(subject uuid,target_store bigint,target_offer bigint,
 request_key uuid,shipment_key uuid,target_stock uuid,branch uuid,action text,units integer,reference text,lot uuid,untracked boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; s inventory.stock%ROWTYPE; located inventory.stock%ROWTYPE;
 p inventory.stock_shipments%ROWTYPE; old inventory.stock_shipment_events%ROWTYPE;
 intent jsonb; result jsonb; enabled boolean; remaining bigint; after_qty bigint; movement_stock uuid;
 movement_kind text; before_qty integer; movement_unit text;
 tracked bigint; kinds bigint; loose bigint; selected_qty integer;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR
 action IS NULL OR action NOT IN ('dispatch','receive','return','loss') OR units IS NULL OR units<1 OR
 reference IS NULL OR char_length(reference) NOT BETWEEN 1 AND 120 OR reference<>btrim(reference) OR reference ~ '[[:cntrl:]]' OR
 (action='dispatch' AND (shipment_key IS NOT NULL OR target_stock IS NULL OR branch IS NULL)) OR
 (action<>'dispatch' AND (shipment_key IS NULL OR target_stock IS NOT NULL OR branch IS NOT NULL))
 THEN RETURN '400'::jsonb; END IF;
 IF untracked IS NULL OR (lot IS NOT NULL AND (lot='00000000-0000-0000-0000-000000000000'::uuid OR untracked))
  OR (action='dispatch' AND (lot IS NOT NULL OR untracked)) THEN RETURN '400'::jsonb; END IF;
 intent:=jsonb_build_object('store',target_store,'offer',target_offer,'shipment',shipment_key,'stock',target_stock,
  'branch',branch,'action',action,'units',units,'reference',reference);
 IF lot IS NOT NULL THEN intent:=intent||jsonb_build_object('lotId',lot); END IF;
 IF untracked THEN intent:=intent||jsonb_build_object('untracked',true); END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.shipment:'||request_key::text,0));
 SELECT * INTO old FROM inventory.stock_shipment_events WHERE request_id=request_key;
 IF FOUND THEN
  IF old.actor_id=actor AND old.intent=intent THEN RETURN old.result; END IF;
  RETURN '409'::jsonb;
 END IF;
 IF action='dispatch' THEN
  SELECT stock.* INTO s FROM inventory.stock stock JOIN catalog.store_items i ON i.stock_id=stock.id
   WHERE i.store_id=target_store AND i.id=target_offer AND stock.id=target_stock AND stock.branch_id IS NULL FOR UPDATE OF stock;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT b.enabled INTO enabled FROM merchants.store_branches b WHERE b.store_id=target_store AND b.id=branch FOR SHARE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF NOT enabled OR s.available_qty<units OR EXISTS(SELECT FROM inventory.stock_shipments sh WHERE sh.stock_id=s.id AND sh.reference=record_stock_shipment_lot_legacy.reference)
   OR EXISTS(SELECT FROM catalog.store_items WHERE stock_id=s.id AND revision=9223372036854775807)
  THEN RETURN '409'::jsonb; END IF;
  INSERT INTO inventory.stock_shipments(id,actor_id,store_id,offer_id,stock_id,branch_id,unit,reference,quantity)
   VALUES(request_key,actor,target_store,target_offer,s.id,branch,s.unit,reference,units) RETURNING * INTO p;
  movement_stock:=s.id; movement_kind:='transfer_out'; before_qty:=s.available_qty;
  after_qty:=s.available_qty::bigint-units; movement_unit:=s.unit;
  UPDATE inventory.stock SET available_qty=after_qty WHERE id=s.id;
 ELSE
  SELECT * INTO p FROM inventory.stock_shipments WHERE id=shipment_key AND store_id=target_store AND offer_id=target_offer FOR UPDATE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  remaining:=p.quantity::bigint-p.received-p.returned-p.lost;
  IF units>remaining THEN RETURN '409'::jsonb; END IF;
  SELECT coalesce(sum(quantity::bigint),0),count(*) FILTER(WHERE quantity>0)
   INTO tracked,kinds FROM inventory.shipment_lot_balances WHERE shipment_id=p.id;
  loose:=remaining-tracked;
  IF loose<0 THEN RETURN '409'::jsonb; END IF;
  IF lot IS NOT NULL THEN
   SELECT quantity INTO selected_qty FROM inventory.shipment_lot_balances WHERE shipment_id=p.id AND lot_id=lot;
   IF NOT FOUND OR selected_qty<units THEN RETURN '409'::jsonb; END IF;
  ELSIF untracked THEN
   IF loose<units THEN RETURN '409'::jsonb; END IF;
  ELSIF kinds+(CASE WHEN loose>0 THEN 1 ELSE 0 END)>1 THEN RETURN '409'::jsonb;
  END IF;
  SELECT * INTO s FROM inventory.stock WHERE id=p.stock_id FOR UPDATE;
  IF NOT FOUND OR s.unit<>p.unit OR EXISTS(SELECT FROM catalog.store_items WHERE stock_id=s.id AND revision=9223372036854775807)
  THEN RETURN '409'::jsonb; END IF;
  IF action='receive' THEN
   SELECT b.enabled INTO enabled FROM merchants.store_branches b WHERE b.store_id=target_store AND b.id=p.branch_id FOR SHARE;
   IF NOT FOUND OR NOT enabled THEN RETURN '409'::jsonb; END IF;
   SELECT * INTO located FROM inventory.stock WHERE parent_stock_id=s.id AND branch_id=p.branch_id FOR UPDATE;
   IF coalesce(located.available_qty,0)::bigint+units>2147483647 THEN RETURN '409'::jsonb; END IF;
   IF located.id IS NULL THEN
    INSERT INTO inventory.stock(sku_id,unit,available_qty,parent_stock_id,branch_store_id,branch_id)
    VALUES(s.sku_id,s.unit,0,s.id,target_store,p.branch_id) RETURNING * INTO located;
    INSERT INTO inventory.movements(stock_id,kind,origin,unit,available_after) VALUES(located.id,'opening','native',s.unit,0);
   END IF;
   movement_stock:=located.id; movement_kind:='transfer_in'; before_qty:=located.available_qty;
   after_qty:=located.available_qty::bigint+units; movement_unit:=located.unit;
   UPDATE inventory.stock SET available_qty=after_qty WHERE id=located.id;
   UPDATE inventory.stock_shipments SET received=received+units WHERE id=p.id RETURNING * INTO p;
  ELSIF action='return' THEN
   IF s.available_qty::bigint+units>2147483647 THEN RETURN '409'::jsonb; END IF;
   movement_stock:=s.id; movement_kind:='transfer_in'; before_qty:=s.available_qty;
   after_qty:=s.available_qty::bigint+units; movement_unit:=s.unit;
   UPDATE inventory.stock SET available_qty=after_qty WHERE id=s.id;
   UPDATE inventory.stock_shipments SET returned=returned+units WHERE id=p.id RETURNING * INTO p;
  ELSE
   UPDATE inventory.stock_shipments SET lost=lost+units WHERE id=p.id RETURNING * INTO p;
  END IF;
 END IF;
 result:=inventory.shipment_json(p);
 INSERT INTO inventory.stock_shipment_events(request_id,shipment_id,actor_id,intent,result)
 VALUES(request_key,p.id,actor,intent,result);
 IF movement_stock IS NOT NULL THEN
  INSERT INTO inventory.movements(stock_id,kind,origin,previous_unit,unit,available_before,available_after,quantity,shipment_event_id)
  VALUES(movement_stock,movement_kind,'native',movement_unit,movement_unit,before_qty,after_qty,units,request_key);
  PERFORM catalog.bump_stock_offer_revisions(s.id);
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
