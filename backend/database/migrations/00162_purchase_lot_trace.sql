-- +goose Up
CREATE TABLE inventory.purchase_receipt_lots (
 receipt_id uuid PRIMARY KEY REFERENCES inventory.purchase_order_receipts(receipt_id),
 store_id bigint NOT NULL, stock_id uuid NOT NULL REFERENCES inventory.stock(id),
 lot_code text NOT NULL CHECK(char_length(lot_code) BETWEEN 1 AND 80 AND lot_code=btrim(lot_code) AND lot_code !~ '[[:cntrl:]]'),
 expires_on date CHECK(expires_on IS NULL OR expires_on BETWEEN DATE '1900-01-01' AND DATE '2090-12-31')
);
CREATE INDEX purchase_receipt_lots_identity ON inventory.purchase_receipt_lots(store_id,stock_id,lot_code);
REVOKE ALL ON inventory.purchase_receipt_lots FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_purchase_order_base(subject uuid,target_store bigint,target_offer bigint,order_key uuid,
 request_key uuid,target_stock uuid,branch uuid,units integer,delivery_reference text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE p inventory.purchase_orders%ROWTYPE; received bigint; receipt jsonb; linked uuid;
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
  IF NOT EXISTS(SELECT FROM inventory.stock WHERE id=target_stock AND unit=p.unit FOR UPDATE) THEN RETURN '409'::jsonb; END IF;
  IF EXISTS(SELECT FROM inventory.stock_receipts WHERE request_id=request_key) THEN RETURN '409'::jsonb; END IF;
  SELECT coalesce(sum(r.quantity),0) INTO received FROM inventory.purchase_order_receipts l
   JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id WHERE l.order_id=order_key;
  IF received+units>p.quantity THEN RETURN '409'::jsonb; END IF;
 END IF;
 IF branch IS NULL THEN
  receipt:=inventory.receive_stock(subject,target_store,target_offer,request_key,target_stock,units,delivery_reference);
 ELSE
  receipt:=inventory.receive_branch_stock(subject,target_store,target_offer,request_key,target_stock,branch,units,delivery_reference);
 END IF;
 IF jsonb_typeof(receipt)<>'object' THEN RETURN receipt; END IF;
 IF linked IS NULL THEN INSERT INTO inventory.purchase_order_receipts VALUES(request_key,order_key); END IF;
 RETURN receipt;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_purchase_order_base(uuid,bigint,bigint,uuid,uuid,uuid,uuid,integer,text) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.receive_purchase_order(subject uuid,target_store bigint,target_offer bigint,order_key uuid,
 request_key uuid,target_stock uuid,branch uuid,units integer,delivery_reference text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM inventory.purchase_orders WHERE id=order_key AND store_id=target_store
  AND offer_id=target_offer AND stock_id=target_stock FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.receipt:'||request_key::text,0));
 IF EXISTS(SELECT FROM inventory.purchase_receipt_lots WHERE receipt_id=request_key) THEN RETURN '409'::jsonb; END IF;
 RETURN inventory.receive_purchase_order_base(subject,target_store,target_offer,order_key,request_key,target_stock,branch,units,delivery_reference);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_purchase_order(uuid,bigint,bigint,uuid,uuid,uuid,uuid,integer,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.receive_purchase_order(uuid,bigint,bigint,uuid,uuid,uuid,uuid,integer,text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_lot_json(l inventory.purchase_receipt_lots) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('requestId',r.request_id,'orderId',p.order_id,'itemId',r.offer_id,'stockId',r.stock_id,
 'lotCode',l.lot_code,'expiresOn',to_char(l.expires_on,'YYYY-MM-DD'),'quantity',r.quantity,'reference',r.reference,
 'branchId',r.receipt->'branchId','recordedAt',r.recorded_at)
 FROM inventory.stock_receipts r JOIN inventory.purchase_order_receipts p ON p.receipt_id=r.request_id
 WHERE r.request_id=l.receipt_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_lot_json(inventory.purchase_receipt_lots) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_purchase_lot(subject uuid,target_store bigint,target_offer bigint,order_key uuid,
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
 receipt:=inventory.receive_purchase_order_base(subject,target_store,target_offer,order_key,request_key,target_stock,branch,units,delivery_reference);
 IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RETURN receipt; END IF;
 IF prior.receipt_id IS NULL THEN
  INSERT INTO inventory.purchase_receipt_lots VALUES(request_key,target_store,target_stock,code,expiry) RETURNING * INTO l;
 ELSE l:=prior; END IF;
 RETURN jsonb_build_object('receipt',receipt,'lot',inventory.purchase_lot_json(l));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_purchase_lot(uuid,bigint,bigint,uuid,uuid,uuid,uuid,integer,text,text,date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.receive_purchase_lot(uuid,bigint,bigint,uuid,uuid,uuid,uuid,integer,text,text,date) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_lot_page(subject uuid,target_store bigint,target_offer bigint,before_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE boundary inventory.stock_receipts%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS
  (SELECT FROM catalog.store_items WHERE id=target_offer AND store_id=target_store) THEN RETURN '404'::jsonb; END IF;
 IF before_id IS NOT NULL THEN
  SELECT * INTO boundary FROM inventory.stock_receipts WHERE request_id=before_id AND store_id=target_store AND offer_id=target_offer;
  IF NOT FOUND OR NOT EXISTS(SELECT FROM inventory.purchase_receipt_lots WHERE receipt_id=before_id) THEN RETURN '404'::jsonb; END IF;
 END IF;
 RETURN coalesce((SELECT jsonb_agg(inventory.purchase_lot_json(l) ORDER BY r.recorded_at DESC,r.request_id DESC)
  FROM (SELECT x.* FROM inventory.purchase_receipt_lots x JOIN inventory.stock_receipts y ON y.request_id=x.receipt_id
   WHERE y.store_id=target_store AND y.offer_id=target_offer AND
    (before_id IS NULL OR (y.recorded_at,y.request_id)<(boundary.recorded_at,boundary.request_id))
   ORDER BY y.recorded_at DESC,y.request_id DESC LIMIT 100) l
  JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_lot_page(uuid,bigint,bigint,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.purchase_lot_page(uuid,bigint,bigint,uuid) TO scope_runtime;
-- +goose Down
-- Preserve receipt trace and stock evidence through forward recovery.
