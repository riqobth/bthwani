-- +goose Up
CREATE TABLE inventory.count_approvals (
 request_id uuid PRIMARY KEY,
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 command jsonb NOT NULL,
 receipt jsonb NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
REVOKE ALL ON inventory.count_approvals FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.approve_stock_count(subject uuid,target_store bigint,target_offer bigint,
 request_key uuid,target_stock uuid,branch uuid,lot uuid,lot_count boolean,expected bigint,physical integer,reason text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; prior inventory.count_approvals%ROWTYPE; command jsonb; result jsonb; held bigint; difference bigint;
 stock_row inventory.stock%ROWTYPE;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR
  target_stock IS NULL OR lot_count IS NULL OR (lot_count AND branch IS NOT NULL) OR
  (NOT lot_count AND lot IS NOT NULL) OR expected IS NULL OR expected<1 OR physical IS NULL OR physical<0 OR
  (reason IS NOT NULL AND (length(reason) NOT BETWEEN 1 AND 240 OR reason<>btrim(reason) OR reason ~ '[[:cntrl:]]'))
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.count-approval:'||request_key::text,0));
 command:=jsonb_build_object('store',target_store,'offer',target_offer,'stock',target_stock,'branch',branch,
  'lot',lot,'lotCount',lot_count,'expected',expected,'physical',physical,'reason',reason);
 SELECT * INTO prior FROM inventory.count_approvals WHERE request_id=request_key;
 IF FOUND THEN
  IF prior.actor_id=actor AND prior.command=command THEN RETURN prior.receipt; END IF;
  RETURN '409'::jsonb;
 END IF;
 -- Old clients may recover a committed receipt. They cannot create a new count.
 IF reason IS NULL THEN
  IF lot_count AND EXISTS(SELECT FROM inventory.lot_counts WHERE request_id=request_key) THEN
   RETURN inventory.count_stock_lot(subject,target_store,target_offer,request_key,target_stock,lot,expected,physical);
  ELSIF NOT lot_count AND branch IS NULL AND EXISTS(SELECT FROM inventory.central_counts WHERE request_id=request_key) THEN
   RETURN inventory.count_central_stock(subject,target_store,target_offer,request_key,target_stock,expected,physical);
  ELSIF NOT lot_count AND branch IS NOT NULL AND EXISTS(SELECT FROM inventory.branch_counts WHERE request_id=request_key) THEN
   RETURN inventory.count_branch_stock(subject,target_store,target_offer,request_key,target_stock,branch,expected,physical);
  END IF;
  RETURN '400'::jsonb;
 END IF;
 IF EXISTS(SELECT FROM inventory.central_counts WHERE request_id=request_key)
  OR EXISTS(SELECT FROM inventory.branch_counts WHERE request_id=request_key)
  OR EXISTS(SELECT FROM inventory.lot_counts WHERE request_id=request_key) THEN RETURN '409'::jsonb; END IF;
 IF lot_count THEN
  result:=inventory.count_stock_lot(subject,target_store,target_offer,request_key,target_stock,lot,expected,physical);
 ELSIF branch IS NULL THEN
  result:=inventory.count_central_stock(subject,target_store,target_offer,request_key,target_stock,expected,physical);
 ELSE
  result:=inventory.count_branch_stock(subject,target_store,target_offer,request_key,target_stock,branch,expected,physical);
 END IF;
 IF jsonb_typeof(result)<>'object' THEN RETURN result; END IF;
 held:=coalesce((result->>'heldQty')::bigint,(result->>'held')::bigint);
 difference:=physical::bigint-((result->>'availableBefore')::bigint+held);
 -- A matching count still establishes a new reviewed basis. The aggregate
 -- writers omit a movement when the quantity is unchanged; fence that basis.
 IF NOT lot_count AND difference=0 THEN
  SELECT * INTO STRICT stock_row FROM inventory.stock WHERE id=target_stock;
  INSERT INTO inventory.movements(stock_id,kind,origin,previous_unit,unit,available_before,available_after)
   VALUES(stock_row.id,'recount','native',stock_row.unit,stock_row.unit,stock_row.available_qty,stock_row.available_qty);
  PERFORM catalog.bump_stock_offer_revisions(stock_row.catalog_stock_id);
 END IF;
 result:=result||jsonb_build_object('reason',reason,'differenceQty',difference::text,'approvedBy',actor::text);
 INSERT INTO inventory.count_approvals(request_id,actor_id,command,receipt) VALUES(request_key,actor,command,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.count_central_stock(uuid,bigint,bigint,uuid,uuid,bigint,integer),
 inventory.count_branch_stock(uuid,bigint,bigint,uuid,uuid,uuid,bigint,integer),
 inventory.count_stock_lot(uuid,bigint,bigint,uuid,uuid,uuid,bigint,integer) FROM scope_runtime;
REVOKE ALL ON FUNCTION inventory.approve_stock_count(uuid,bigint,bigint,uuid,uuid,uuid,uuid,boolean,bigint,integer,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.approve_stock_count(uuid,bigint,bigint,uuid,uuid,uuid,uuid,boolean,bigint,integer,text) TO scope_runtime;
-- +goose Down
-- Retain count approvals and historical receipts through forward recovery.
