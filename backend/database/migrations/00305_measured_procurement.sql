-- +goose Up
-- Purchases retain the physical kind captured at creation. Legacy orders
-- remain untyped; the stock identity and unit period cannot be rewritten.
ALTER TABLE inventory.purchase_orders ADD COLUMN measured_kind text
 CHECK(measured_kind IN ('mass','volume','length'));
UPDATE inventory.purchase_orders p SET measured_kind=v.kind
 FROM inventory.variable_sale_units v WHERE v.stock_id=p.stock_id;
ALTER TABLE inventory.purchase_order_cancellations ADD COLUMN actor_id bigint REFERENCES identity.people(id);

-- +goose StatementBegin
CREATE FUNCTION inventory.capture_purchase_kind() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 SELECT v.kind INTO NEW.measured_kind FROM inventory.variable_sale_units v WHERE v.stock_id=NEW.stock_id;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.capture_purchase_kind() FROM PUBLIC,scope_runtime;
CREATE TRIGGER capture_purchase_kind BEFORE INSERT ON inventory.purchase_orders
 FOR EACH ROW EXECUTE FUNCTION inventory.capture_purchase_kind();

-- +goose StatementBegin
CREATE FUNCTION inventory.preserve_purchase_identity() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
 IF (NEW.id,NEW.request_id,NEW.actor_id,NEW.store_id,NEW.offer_id,NEW.stock_id,NEW.unit,
     NEW.quantity,NEW.supplier,NEW.stock_unit_epoch,NEW.measured_kind)
 IS DISTINCT FROM
    (OLD.id,OLD.request_id,OLD.actor_id,OLD.store_id,OLD.offer_id,OLD.stock_id,OLD.unit,
     OLD.quantity,OLD.supplier,OLD.stock_unit_epoch,OLD.measured_kind)
 THEN RAISE EXCEPTION 'immutable purchase identity' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.preserve_purchase_identity() FROM PUBLIC,scope_runtime;
CREATE TRIGGER preserve_purchase_identity BEFORE UPDATE ON inventory.purchase_orders
 FOR EACH ROW EXECUTE FUNCTION inventory.preserve_purchase_identity();

-- +goose StatementBegin
CREATE FUNCTION inventory.measured_purchase_matches(target_store bigint,target_offer bigint,
 kind text,order_key uuid,target_stock uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT EXISTS(SELECT FROM inventory.purchase_orders p
  JOIN inventory.variable_sale_units v ON v.stock_id=p.stock_id AND v.kind=p.measured_kind
  WHERE p.id=order_key AND p.store_id=target_store AND p.offer_id=target_offer
    AND p.stock_id=target_stock AND p.measured_kind=$3);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.measured_purchase_matches(bigint,bigint,text,uuid,uuid) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.create_measured_purchase(subject uuid,target_store bigint,target_offer bigint,kind text,
 request_key uuid,supplier uuid,supplier_name text,units integer,expected_stock uuid,expected_epoch bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; prior inventory.purchase_orders%ROWTYPE; s inventory.suppliers%ROWTYPE;
 root uuid; epoch bigint; result jsonb;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF kind IS NULL OR kind NOT IN ('mass','volume','length') OR expected_stock IS NULL OR
  expected_epoch IS NULL OR expected_epoch<0 OR supplier IS NULL OR units IS NULL OR units<1 OR
  request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR
  supplier_name IS NULL OR char_length(supplier_name) NOT BETWEEN 1 AND 120 OR
  supplier_name<>btrim(supplier_name) OR supplier_name ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.purchase:'||request_key::text,0));
 SELECT * INTO prior FROM inventory.purchase_orders WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.actor_id,prior.store_id,prior.offer_id,prior.stock_id,prior.stock_unit_epoch,
      prior.measured_kind,prior.supplier_id,prior.supplier,prior.quantity)
   IS DISTINCT FROM (actor,target_store,target_offer,expected_stock,expected_epoch,kind,supplier,supplier_name,units)
  THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('id',prior.id,'requestId',prior.request_id,'storeId',prior.store_id,
   'itemId',prior.offer_id,'stockId',prior.stock_id,'supplier',prior.supplier,
   'quantity',prior.quantity,'unit',prior.unit,'supplierId',prior.supplier_id);
 END IF;
 SELECT i.stock_id INTO root FROM catalog.store_items i
  JOIN inventory.stock st ON st.id=i.stock_id AND st.parent_stock_id IS NULL
  JOIN inventory.variable_sale_units v ON v.stock_id=st.id AND v.kind=create_measured_purchase.kind
  WHERE i.store_id=target_store AND i.id=target_offer FOR SHARE OF st;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT coalesce(max(m.id),0) INTO epoch FROM inventory.movements m WHERE m.stock_id=root AND m.kind='unit_recount';
 IF (root,epoch) IS DISTINCT FROM (expected_stock,expected_epoch) THEN RETURN '409'::jsonb; END IF;
 SELECT * INTO s FROM inventory.suppliers WHERE id=supplier AND store_id=target_store FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF NOT s.active OR s.name IS DISTINCT FROM supplier_name THEN RETURN '409'::jsonb; END IF;
 result:=inventory.create_purchase_order_legacy(subject,target_store,target_offer,request_key,supplier_name,units);
 IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN RETURN result; END IF;
 UPDATE inventory.purchase_orders p SET supplier_id=create_measured_purchase.supplier WHERE p.request_id=create_measured_purchase.request_key;
 RETURN result||jsonb_build_object('supplierId',supplier);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.create_measured_purchase(uuid,bigint,bigint,text,uuid,uuid,text,integer,uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.create_measured_purchase(uuid,bigint,bigint,text,uuid,uuid,text,integer,uuid,bigint) TO scope_runtime;

-- The private receipt owner is reached only by typed or discrete guarded entry points.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.receive_purchase_order_base(subject uuid,target_store bigint,target_offer bigint,order_key uuid,
 request_key uuid,target_stock uuid,branch uuid,units integer,delivery_reference text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE p inventory.purchase_orders%ROWTYPE; received bigint; receipt jsonb; linked uuid; epoch bigint;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO p FROM inventory.purchase_orders WHERE id=order_key AND store_id=target_store
  AND offer_id=target_offer AND stock_id=target_stock FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR units IS NULL OR units<1 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.receipt:'||request_key::text,0));
 SELECT order_id INTO linked FROM inventory.purchase_order_receipts WHERE receipt_id=request_key;
 IF FOUND AND linked<>order_key THEN RETURN '409'::jsonb; END IF;
 IF linked IS NULL THEN
  IF EXISTS(SELECT FROM inventory.purchase_order_cancellations WHERE order_id=order_key) THEN RETURN '409'::jsonb; END IF;
  IF NOT EXISTS(SELECT FROM inventory.stock WHERE id=target_stock AND unit=p.unit FOR UPDATE) THEN RETURN '409'::jsonb; END IF;
  SELECT coalesce(max(id),0) INTO epoch FROM inventory.movements WHERE stock_id=target_stock AND kind='unit_recount';
  IF p.stock_unit_epoch<>epoch THEN RETURN '409'::jsonb; END IF;
  IF EXISTS(SELECT FROM inventory.stock_receipts WHERE request_id=request_key) THEN RETURN '409'::jsonb; END IF;
  SELECT coalesce(sum(r.quantity),0) INTO received FROM inventory.purchase_order_receipts l
   JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id WHERE l.order_id=order_key;
  IF received+units>p.quantity THEN RETURN '409'::jsonb; END IF;
 END IF;
 IF branch IS NULL THEN
  receipt:=inventory.receive_stock_legacy(subject,target_store,target_offer,request_key,target_stock,units,delivery_reference);
 ELSE
  receipt:=inventory.receive_branch_stock_legacy(subject,target_store,target_offer,request_key,target_stock,branch,units,delivery_reference);
 END IF;
 IF jsonb_typeof(receipt)<>'object' THEN RETURN receipt; END IF;
 IF linked IS NULL THEN INSERT INTO inventory.purchase_order_receipts VALUES(request_key,order_key); END IF;
 RETURN receipt;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_purchase_order_base(uuid,bigint,bigint,uuid,uuid,uuid,uuid,integer,text) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.receive_purchase_lot_legacy(subject uuid,target_store bigint,target_offer bigint,order_key uuid,
 request_key uuid,target_stock uuid,branch uuid,units integer,delivery_reference text,code text,expiry date)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE prior inventory.purchase_receipt_lots%ROWTYPE; receipt jsonb; l inventory.purchase_receipt_lots%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF code IS NULL OR char_length(code) NOT BETWEEN 1 AND 80 OR code<>btrim(code) OR code ~ '[[:cntrl:]]' OR
  (expiry IS NOT NULL AND expiry NOT BETWEEN DATE '1900-01-01' AND DATE '2090-12-31') THEN RETURN '400'::jsonb; END IF;
 PERFORM 1 FROM inventory.purchase_orders WHERE id=order_key AND store_id=target_store
  AND offer_id=target_offer AND stock_id=target_stock FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.receipt:'||request_key::text,0));
 SELECT * INTO prior FROM inventory.purchase_receipt_lots WHERE receipt_id=request_key;
 IF FOUND THEN
  IF (prior.store_id,prior.stock_id,prior.lot_code,prior.expires_on)
   IS DISTINCT FROM (target_store,target_stock,code,expiry) THEN RETURN '409'::jsonb; END IF;
 ELSE
  IF EXISTS(SELECT FROM inventory.stock_receipts WHERE request_id=request_key) THEN RETURN '409'::jsonb; END IF;
  IF expiry IS NOT NULL AND expiry<timezone('Asia/Aden',clock_timestamp())::date THEN RETURN '409'::jsonb; END IF;
 END IF;
 PERFORM 1 FROM inventory.stock WHERE id=target_stock FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF EXISTS(SELECT FROM inventory.purchase_receipt_lots WHERE store_id=target_store AND stock_id=target_stock
  AND lot_code=code AND expires_on IS DISTINCT FROM expiry) THEN RETURN '409'::jsonb; END IF;
 IF EXISTS(SELECT FROM inventory.stock_lots sl WHERE sl.root_stock_id=target_stock
  AND sl.code=receive_purchase_lot_legacy.code AND sl.expires_on IS DISTINCT FROM expiry) THEN RETURN '409'::jsonb; END IF;
 receipt:=inventory.receive_purchase_order_base(subject,target_store,target_offer,order_key,request_key,target_stock,branch,units,delivery_reference);
 IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RETURN receipt; END IF;
 IF prior.receipt_id IS NULL THEN
  INSERT INTO inventory.purchase_receipt_lots VALUES(request_key,target_store,target_stock,code,expiry) RETURNING * INTO l;
 ELSE l:=prior; END IF;
 RETURN jsonb_build_object('receipt',receipt,'lot',inventory.purchase_lot_json(l));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_purchase_lot_legacy(uuid,bigint,bigint,uuid,uuid,uuid,uuid,integer,text,text,date) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.cancel_purchase_order_legacy(subject uuid,target_store bigint,target_offer bigint,order_key uuid,
 request_key uuid,target_stock uuid,expected_units integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; p inventory.purchase_orders%ROWTYPE; c inventory.purchase_order_cancellations%ROWTYPE; received bigint;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF expected_units IS NULL OR expected_units<1 OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO p FROM inventory.purchase_orders WHERE id=order_key AND store_id=target_store
  AND offer_id=target_offer AND stock_id=target_stock FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.purchase-cancel:'||request_key::text,0));
 SELECT * INTO c FROM inventory.purchase_order_cancellations WHERE request_id=request_key;
 IF FOUND THEN
  IF c.order_id<>order_key OR c.quantity<>expected_units OR (c.actor_id IS NOT NULL AND c.actor_id<>actor) THEN RETURN '409'::jsonb; END IF;
 ELSE
  IF EXISTS(SELECT FROM inventory.purchase_order_cancellations WHERE order_id=order_key) THEN RETURN '409'::jsonb; END IF;
  SELECT coalesce(sum(r.quantity),0) INTO received FROM inventory.purchase_order_receipts l
   JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id WHERE l.order_id=order_key;
  IF p.quantity-received<>expected_units THEN RETURN '409'::jsonb; END IF;
  INSERT INTO inventory.purchase_order_cancellations(request_id,order_id,quantity,actor_id)
  VALUES(request_key,order_key,p.quantity-received,actor) RETURNING * INTO c;
 END IF;
 RETURN jsonb_build_object('requestId',c.request_id,'orderId',c.order_id,'stockId',p.stock_id,
  'cancelled',c.quantity,'recordedAt',c.recorded_at);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.cancel_purchase_order_legacy(uuid,bigint,bigint,uuid,uuid,uuid,integer) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.receive_measured_stock(subject uuid,target_store bigint,target_offer bigint,kind text,
 request_key uuid,target_stock uuid,units integer,delivery_reference text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT EXISTS(SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
   WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=$4) THEN RETURN '404'::jsonb; END IF;
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.receipt:'||request_key::text,0));
 IF EXISTS(SELECT FROM inventory.purchase_order_receipts WHERE receipt_id=request_key) THEN RETURN '409'::jsonb; END IF;
 IF EXISTS(SELECT FROM inventory.measured_receipt_lots WHERE receipt_id=request_key)
 THEN RETURN '409'::jsonb; END IF;
 RETURN inventory.receive_stock_legacy(subject,target_store,target_offer,request_key,target_stock,units,delivery_reference);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_measured_stock(uuid,bigint,bigint,text,uuid,uuid,integer,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.receive_measured_stock(uuid,bigint,bigint,text,uuid,uuid,integer,text) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.receive_measured_lot(subject uuid,target_store bigint,target_offer bigint,kind text,
 request_key uuid,target_stock uuid,units integer,delivery_reference text,code text,expiry date)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
 result:=inventory.receive_stock_legacy(subject,target_store,target_offer,request_key,target_stock,units,delivery_reference);
 IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN RETURN result; END IF;
 IF prior.receipt_id IS NULL THEN
  INSERT INTO inventory.measured_receipt_lots VALUES(request_key,target_store,target_stock,code,expiry) RETURNING * INTO prior;
 END IF;
 SELECT * INTO STRICT receipt FROM inventory.stock_receipts WHERE request_id=request_key;
 RETURN jsonb_build_object('receipt',result,'lot',jsonb_build_object('requestId',request_key,
  'stockId',target_stock,'code',prior.lot_code,'expiresOn',to_char(prior.expires_on,'YYYY-MM-DD'),
  'quantity',receipt.quantity,'unit',result->>'unit'));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_measured_lot(uuid,bigint,bigint,text,uuid,uuid,integer,text,text,date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.receive_measured_lot(uuid,bigint,bigint,text,uuid,uuid,integer,text,text,date) TO scope_runtime;

-- Separate the projections at their owners. A legacy caller cannot interpret
-- a measured quantity as a count, including in store-wide lot search.
ALTER FUNCTION inventory.purchase_order_page(uuid,bigint,bigint,uuid) RENAME TO purchase_order_history;
ALTER FUNCTION inventory.purchase_lot_page(uuid,bigint,bigint,uuid) RENAME TO purchase_lot_history;
ALTER FUNCTION inventory.purchase_rejection_page(uuid,bigint,bigint,uuid,uuid) RENAME TO purchase_rejection_history;
ALTER FUNCTION inventory.purchase_receipt_page(uuid,bigint,bigint,uuid,uuid) RENAME TO purchase_receipt_history;
REVOKE ALL ON FUNCTION inventory.purchase_order_history(uuid,bigint,bigint,uuid),
 inventory.purchase_lot_history(uuid,bigint,bigint,uuid),
 inventory.purchase_rejection_history(uuid,bigint,bigint,uuid,uuid),
 inventory.purchase_receipt_history(uuid,bigint,bigint,uuid,uuid) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_order_page(subject uuid,target_store bigint,target_offer bigint,before_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR inventory.is_variable_offer(target_store,target_offer)
 THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.purchase_order_history(subject,target_store,target_offer,before_id);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_lot_page(subject uuid,target_store bigint,target_offer bigint,before_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR inventory.is_variable_offer(target_store,target_offer)
 THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.purchase_lot_history(subject,target_store,target_offer,before_id);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_rejection_page(subject uuid,target_store bigint,target_offer bigint,order_key uuid,before_key uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR inventory.is_variable_offer(target_store,target_offer)
 THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.purchase_rejection_history(subject,target_store,target_offer,order_key,before_key);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_receipt_page(subject uuid,target_store bigint,target_offer bigint,order_key uuid,before_key uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR inventory.is_variable_offer(target_store,target_offer)
 THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.purchase_receipt_history(subject,target_store,target_offer,order_key,before_key);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_order_page(uuid,bigint,bigint,uuid),
 inventory.purchase_lot_page(uuid,bigint,bigint,uuid),
 inventory.purchase_rejection_page(uuid,bigint,bigint,uuid,uuid),
 inventory.purchase_receipt_page(uuid,bigint,bigint,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.purchase_order_page(uuid,bigint,bigint,uuid),
 inventory.purchase_lot_page(uuid,bigint,bigint,uuid),
 inventory.purchase_rejection_page(uuid,bigint,bigint,uuid,uuid),
 inventory.purchase_receipt_page(uuid,bigint,bigint,uuid,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.purchase_lot_search(subject uuid,target_store bigint,code text,before_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE boundary inventory.stock_receipts%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF code IS NULL OR char_length(code) NOT BETWEEN 1 AND 80 OR code<>btrim(code) OR code ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 IF before_id IS NOT NULL THEN
  SELECT r.* INTO boundary FROM inventory.stock_receipts r
   JOIN inventory.purchase_receipt_lots l ON l.receipt_id=r.request_id
   JOIN inventory.purchase_order_receipts pr ON pr.receipt_id=r.request_id
   JOIN inventory.purchase_orders p ON p.id=pr.order_id AND p.measured_kind IS NULL
   WHERE r.request_id=before_id AND l.store_id=target_store AND l.lot_code=code;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 END IF;
 RETURN coalesce((SELECT jsonb_agg(inventory.purchase_lot_json(l) ORDER BY r.recorded_at DESC,r.request_id DESC)
  FROM (SELECT x.* FROM inventory.purchase_receipt_lots x JOIN inventory.stock_receipts y ON y.request_id=x.receipt_id
   JOIN inventory.purchase_order_receipts pr ON pr.receipt_id=x.receipt_id
   JOIN inventory.purchase_orders p ON p.id=pr.order_id AND p.measured_kind IS NULL
   WHERE x.store_id=target_store AND x.lot_code=code AND
    (before_id IS NULL OR (y.recorded_at,y.request_id)<(boundary.recorded_at,boundary.request_id))
   ORDER BY y.recorded_at DESC,y.request_id DESC LIMIT 100) l
   JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.measured_purchase_page(subject uuid,target_store bigint,target_offer bigint,kind text,
 view_name text,order_key uuid,before_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS(
  SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=measured_purchase_page.kind)
 THEN RETURN '404'::jsonb; END IF;
 CASE view_name
  WHEN 'orders' THEN RETURN inventory.purchase_order_history(subject,target_store,target_offer,before_id);
  WHEN 'lots' THEN RETURN inventory.purchase_lot_history(subject,target_store,target_offer,before_id);
  WHEN 'receipts' THEN
   IF NOT EXISTS(SELECT FROM inventory.purchase_orders p WHERE p.id=order_key AND p.store_id=target_store
     AND p.offer_id=target_offer AND p.measured_kind=measured_purchase_page.kind)
   THEN RETURN '404'::jsonb; END IF;
   RETURN inventory.purchase_receipt_history(subject,target_store,target_offer,order_key,before_id);
  WHEN 'rejections' THEN
   IF NOT EXISTS(SELECT FROM inventory.purchase_orders p WHERE p.id=order_key AND p.store_id=target_store
     AND p.offer_id=target_offer AND p.measured_kind=measured_purchase_page.kind)
   THEN RETURN '404'::jsonb; END IF;
   RETURN inventory.purchase_rejection_history(subject,target_store,target_offer,order_key,before_id);
  ELSE RETURN '400'::jsonb;
 END CASE;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.measured_purchase_page(uuid,bigint,bigint,text,text,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.measured_purchase_page(uuid,bigint,bigint,text,text,uuid,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_measured_purchase(subject uuid,target_store bigint,target_offer bigint,kind text,
 order_key uuid,request_key uuid,target_stock uuid,branch uuid,units integer,delivery_reference text,code text,expiry date)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT
  inventory.measured_purchase_matches(target_store,target_offer,kind,order_key,target_stock)
 THEN RETURN '404'::jsonb; END IF;
 IF code IS NULL THEN
  IF expiry IS NOT NULL THEN RETURN '400'::jsonb; END IF;
  result:=inventory.receive_purchase_order_legacy(subject,target_store,target_offer,order_key,request_key,
    target_stock,branch,units,delivery_reference);
  IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN RETURN result; END IF;
  RETURN jsonb_build_object('receipt',result,'lot',NULL);
 END IF;
 RETURN inventory.receive_purchase_lot_legacy(subject,target_store,target_offer,order_key,request_key,
   target_stock,branch,units,delivery_reference,code,expiry);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_measured_purchase(uuid,bigint,bigint,text,uuid,uuid,uuid,uuid,integer,text,text,date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.receive_measured_purchase(uuid,bigint,bigint,text,uuid,uuid,uuid,uuid,integer,text,text,date) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.cancel_measured_purchase(subject uuid,target_store bigint,target_offer bigint,kind text,
 order_key uuid,request_key uuid,target_stock uuid,units integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT
  inventory.measured_purchase_matches(target_store,target_offer,kind,order_key,target_stock)
 THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.cancel_purchase_order_legacy(subject,target_store,target_offer,order_key,request_key,target_stock,units);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.cancel_measured_purchase(uuid,bigint,bigint,text,uuid,uuid,uuid,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.cancel_measured_purchase(uuid,bigint,bigint,text,uuid,uuid,uuid,integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.reject_measured_purchase(subject uuid,target_store bigint,target_offer bigint,kind text,
 order_key uuid,request_key uuid,target_stock uuid,units integer,delivery_reference text,delivery_reason text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT
  inventory.measured_purchase_matches(target_store,target_offer,kind,order_key,target_stock)
 THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.reject_purchase_delivery_legacy(subject,target_store,target_offer,order_key,request_key,
  target_stock,units,delivery_reference,delivery_reason);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.reject_measured_purchase(uuid,bigint,bigint,text,uuid,uuid,uuid,integer,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.reject_measured_purchase(uuid,bigint,bigint,text,uuid,uuid,uuid,integer,text,text) TO scope_runtime;

-- +goose Down
-- Preserve typed purchase and cancellation evidence through forward recovery.
