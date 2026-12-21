-- +goose Up
CREATE TABLE inventory.purchase_order_cancellations (
 request_id uuid PRIMARY KEY,
 order_id uuid NOT NULL UNIQUE REFERENCES inventory.purchase_orders(id),
 quantity integer NOT NULL CHECK(quantity>0),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
REVOKE ALL ON inventory.purchase_order_cancellations FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.receive_purchase_order_base(subject uuid,target_store bigint,target_offer bigint,order_key uuid,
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
  IF EXISTS(SELECT FROM inventory.purchase_order_cancellations WHERE order_id=order_key) THEN RETURN '409'::jsonb; END IF;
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

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.purchase_order_page(subject uuid,target_store bigint,target_offer bigint,before_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb; boundary inventory.purchase_orders%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS
 (SELECT FROM catalog.store_items WHERE id=target_offer AND store_id=target_store) THEN RETURN '404'::jsonb; END IF;
 IF before_id IS NOT NULL THEN
  SELECT * INTO boundary FROM inventory.purchase_orders WHERE id=before_id AND store_id=target_store AND offer_id=target_offer;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 END IF;
 SELECT coalesce(jsonb_agg(row_data ORDER BY created_at DESC,id DESC),'[]'::jsonb) INTO result FROM (
  SELECT p.id,p.created_at,jsonb_build_object('id',p.id,'requestId',p.request_id,'storeId',p.store_id,
  'itemId',p.offer_id,'stockId',p.stock_id,'supplier',p.supplier,'quantity',p.quantity,'unit',p.unit,
  'cancelled',coalesce((SELECT c.quantity FROM inventory.purchase_order_cancellations c WHERE c.order_id=p.id),0),
  'received',coalesce((SELECT sum(r.quantity) FROM inventory.purchase_order_receipts l
   JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id WHERE l.order_id=p.id),0)) || CASE WHEN p.supplier_id IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('supplierId',p.supplier_id) END row_data
  FROM inventory.purchase_orders p JOIN inventory.stock s ON s.id=p.stock_id
  WHERE p.store_id=target_store AND p.offer_id=target_offer
   AND (before_id IS NULL OR (p.created_at,p.id)<(boundary.created_at,boundary.id))
  ORDER BY p.created_at DESC,p.id DESC LIMIT 100
 ) rows;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.cancel_purchase_order(subject uuid,target_store bigint,target_offer bigint,order_key uuid,
 request_key uuid,target_stock uuid,expected_units integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE p inventory.purchase_orders%ROWTYPE; c inventory.purchase_order_cancellations%ROWTYPE; received bigint;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF expected_units IS NULL OR expected_units<1 OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO p FROM inventory.purchase_orders WHERE id=order_key AND store_id=target_store
  AND offer_id=target_offer AND stock_id=target_stock FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.purchase-cancel:'||request_key::text,0));
 SELECT * INTO c FROM inventory.purchase_order_cancellations WHERE request_id=request_key;
 IF FOUND THEN
  IF c.order_id<>order_key OR c.quantity<>expected_units THEN RETURN '409'::jsonb; END IF;
 ELSE
  IF EXISTS(SELECT FROM inventory.purchase_order_cancellations WHERE order_id=order_key) THEN RETURN '409'::jsonb; END IF;
  SELECT coalesce(sum(r.quantity),0) INTO received FROM inventory.purchase_order_receipts l
   JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id WHERE l.order_id=order_key;
  IF p.quantity-received<>expected_units THEN RETURN '409'::jsonb; END IF;
  INSERT INTO inventory.purchase_order_cancellations(request_id,order_id,quantity)
  VALUES(request_key,order_key,p.quantity-received) RETURNING * INTO c;
 END IF;
 RETURN jsonb_build_object('requestId',c.request_id,'orderId',c.order_id,'stockId',p.stock_id,
  'cancelled',c.quantity,'recordedAt',c.recorded_at);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.cancel_purchase_order(uuid,bigint,bigint,uuid,uuid,uuid,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.cancel_purchase_order(uuid,bigint,bigint,uuid,uuid,uuid,integer) TO scope_runtime;
-- +goose Down
-- Preserve cancellation and receipt evidence through forward recovery.
