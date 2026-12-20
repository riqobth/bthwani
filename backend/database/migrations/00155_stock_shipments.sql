-- +goose Up
CREATE TABLE inventory.stock_shipments (
 id uuid PRIMARY KEY,
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 store_id bigint NOT NULL,
 offer_id bigint NOT NULL REFERENCES catalog.store_items(id),
 stock_id uuid NOT NULL REFERENCES inventory.stock(id),
 branch_id uuid NOT NULL,
 unit text NOT NULL,
 reference text NOT NULL CHECK(char_length(reference) BETWEEN 1 AND 120 AND reference=btrim(reference) AND reference !~ '[[:cntrl:]]'),
 quantity integer NOT NULL CHECK(quantity>0),
 received integer NOT NULL DEFAULT 0 CHECK(received>=0),
 returned integer NOT NULL DEFAULT 0 CHECK(returned>=0),
 lost integer NOT NULL DEFAULT 0 CHECK(lost>=0),
 created_at timestamptz NOT NULL DEFAULT now(),
 CHECK(received::bigint+returned+lost<=quantity),
 FOREIGN KEY(store_id,branch_id) REFERENCES merchants.store_branches(store_id,id),
 UNIQUE(stock_id,reference)
);
CREATE TABLE inventory.stock_shipment_events (
 request_id uuid PRIMARY KEY,
 shipment_id uuid NOT NULL REFERENCES inventory.stock_shipments(id),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 intent jsonb NOT NULL,
 result jsonb NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX stock_shipment_event_page ON inventory.stock_shipment_events(shipment_id,recorded_at DESC,request_id DESC);
CREATE INDEX stock_shipment_page ON inventory.stock_shipments(store_id,offer_id,created_at DESC,id DESC);
REVOKE ALL ON inventory.stock_shipments,inventory.stock_shipment_events FROM PUBLIC,scope_runtime;
ALTER TABLE inventory.movements
 ADD COLUMN shipment_event_id uuid REFERENCES inventory.stock_shipment_events(request_id),
 DROP CONSTRAINT movement_transfer_identity,
 DROP CONSTRAINT movement_quantity_basis,
 ADD CONSTRAINT movement_transfer_identity CHECK((kind IN ('transfer_in','transfer_out'))=
   (transfer_id IS NOT NULL OR shipment_event_id IS NOT NULL)),
 ADD CONSTRAINT movement_shipment_identity CHECK(shipment_event_id IS NULL OR
   (transfer_id IS NULL AND kind IN ('transfer_in','transfer_out'))),
 ADD CONSTRAINT movement_quantity_basis CHECK((order_id IS NOT NULL OR transfer_id IS NOT NULL OR
   receipt_id IS NOT NULL OR shipment_event_id IS NOT NULL)=(quantity IS NOT NULL));
CREATE UNIQUE INDEX stock_shipment_one_movement ON inventory.movements(shipment_event_id) WHERE shipment_event_id IS NOT NULL;

-- +goose StatementBegin
CREATE FUNCTION inventory.protect_shipment_unit() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NEW.unit IS DISTINCT FROM OLD.unit AND EXISTS(SELECT FROM inventory.stock_shipments
  WHERE stock_id=OLD.id AND received::bigint+returned+lost<quantity) THEN
  RAISE EXCEPTION 'stock has outstanding shipments' USING ERRCODE='40001';
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.protect_shipment_unit() FROM PUBLIC,scope_runtime;
CREATE TRIGGER stock_shipment_unit_guard BEFORE UPDATE OF unit ON inventory.stock
 FOR EACH ROW EXECUTE FUNCTION inventory.protect_shipment_unit();

-- +goose StatementBegin
CREATE FUNCTION inventory.shipment_json(s inventory.stock_shipments)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',s.id,'storeId',s.store_id,'itemId',s.offer_id,'stockId',s.stock_id,
 'branchId',s.branch_id,'unit',s.unit,'reference',s.reference,'quantity',s.quantity,
 'received',s.received,'returned',s.returned,'lost',s.lost);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.shipment_json(inventory.stock_shipments) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.record_stock_shipment(subject uuid,target_store bigint,target_offer bigint,
 request_key uuid,shipment_key uuid,target_stock uuid,branch uuid,action text,units integer,reference text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; s inventory.stock%ROWTYPE; located inventory.stock%ROWTYPE;
 p inventory.stock_shipments%ROWTYPE; old inventory.stock_shipment_events%ROWTYPE;
 intent jsonb; result jsonb; enabled boolean; remaining bigint; after_qty bigint; movement_stock uuid;
 movement_kind text; before_qty integer; movement_unit text;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR
 action IS NULL OR action NOT IN ('dispatch','receive','return','loss') OR units IS NULL OR units<1 OR
 reference IS NULL OR char_length(reference) NOT BETWEEN 1 AND 120 OR reference<>btrim(reference) OR reference ~ '[[:cntrl:]]' OR
 (action='dispatch' AND (shipment_key IS NOT NULL OR target_stock IS NULL OR branch IS NULL)) OR
 (action<>'dispatch' AND (shipment_key IS NULL OR target_stock IS NOT NULL OR branch IS NOT NULL))
 THEN RETURN '400'::jsonb; END IF;
 intent:=jsonb_build_object('store',target_store,'offer',target_offer,'shipment',shipment_key,'stock',target_stock,
  'branch',branch,'action',action,'units',units,'reference',reference);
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
  IF NOT enabled OR s.available_qty<units OR EXISTS(SELECT FROM inventory.stock_shipments sh WHERE sh.stock_id=s.id AND sh.reference=record_stock_shipment.reference)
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
REVOKE ALL ON FUNCTION inventory.record_stock_shipment(uuid,bigint,bigint,uuid,uuid,uuid,uuid,text,integer,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.record_stock_shipment(uuid,bigint,bigint,uuid,uuid,uuid,uuid,text,integer,text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.shipment_page(subject uuid,target_store bigint,target_offer bigint,before_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION inventory.shipment_page(uuid,bigint,bigint,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.shipment_page(uuid,bigint,bigint,uuid) TO scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION inventory.shipment_events(subject uuid,target_store bigint,target_offer bigint,shipment uuid,before_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
  ORDER BY e.recorded_at DESC,e.request_id DESC) FROM (
   SELECT * FROM inventory.stock_shipment_events WHERE shipment_id=shipment
    AND (before_id IS NULL OR (recorded_at,request_id)<(boundary.recorded_at,boundary.request_id))
   ORDER BY recorded_at DESC,request_id DESC LIMIT 100) e),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.shipment_events(uuid,bigint,bigint,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.shipment_events(uuid,bigint,bigint,uuid,uuid) TO scope_runtime;
-- +goose Down
-- Preserve shipment and movement evidence through forward recovery.
