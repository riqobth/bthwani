-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT
  inventory.measured_purchase_matches(target_store,target_offer,kind,order_key,target_stock)
 THEN RETURN '404'::jsonb; END IF;
 IF code IS NULL THEN
  IF expiry IS NOT NULL THEN RETURN '400'::jsonb; END IF;
  result:=inventory.apply_purchase_order_receipt(subject,target_store,target_offer,order_key,request_key,
    target_stock,branch,units,delivery_reference);
  IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN RETURN result; END IF;
  RETURN jsonb_build_object('receipt',result,'lot',NULL);
 END IF;
 RETURN inventory.apply_purchase_lot_receipt(subject,target_store,target_offer,order_key,request_key,
   target_stock,branch,units,delivery_reference,code,expiry);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.receive_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_purchase_lot(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.apply_purchase_lot_receipt(subject,target_store,target_offer,order_key,request_key,target_stock,branch,units,delivery_reference,code,expiry);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_purchase_lot(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.receive_purchase_lot(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.apply_purchase_lot_receipt(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
  AND sl.code=apply_purchase_lot_receipt.code AND sl.expires_on IS DISTINCT FROM expiry) THEN RETURN '409'::jsonb; END IF;
 receipt:=inventory.receive_purchase_order_base(subject,target_store,target_offer,order_key,request_key,target_stock,branch,units,delivery_reference);
 IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RETURN receipt; END IF;
 IF prior.receipt_id IS NULL THEN
  INSERT INTO inventory.purchase_receipt_lots VALUES(request_key,target_store,target_stock,code,expiry) RETURNING * INTO l;
 ELSE l:=prior; END IF;
 RETURN jsonb_build_object('receipt',receipt,'lot',inventory.purchase_lot_json(l));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.apply_purchase_lot_receipt(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.apply_purchase_order_receipt(subject,target_store,target_offer,order_key,request_key,target_stock,branch,units,delivery_reference);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.receive_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_purchase_order_base(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
  receipt:=inventory.apply_stock_receipt(subject,target_store,target_offer,request_key,target_stock,units,delivery_reference);
 ELSE
  receipt:=inventory.apply_branch_stock_receipt(subject,target_store,target_offer,request_key,target_stock,branch,units,delivery_reference);
 END IF;
 IF jsonb_typeof(receipt)<>'object' THEN RETURN receipt; END IF;
 IF linked IS NULL THEN INSERT INTO inventory.purchase_order_receipts VALUES(request_key,order_key); END IF;
 RETURN receipt;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_purchase_order_base(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) FROM PUBLIC;
