-- +goose Up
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
-- +goose Down
-- Preserve receipt and unit-period evidence through forward recovery.
