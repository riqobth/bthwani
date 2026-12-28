-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION inventory.reject_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, units integer, delivery_reference text, delivery_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT
  inventory.measured_purchase_matches(target_store,target_offer,kind,order_key,target_stock)
 THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.record_purchase_rejection(subject,target_store,target_offer,order_key,request_key,
  target_stock,units,delivery_reference,delivery_reason);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.reject_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, units integer, delivery_reference text, delivery_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.reject_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, units integer, delivery_reference text, delivery_reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.reject_purchase_delivery(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, units integer, delivery_reference text, delivery_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.record_purchase_rejection(subject,target_store,target_offer,order_key,request_key,target_stock,units,delivery_reference,delivery_reason);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.reject_purchase_delivery(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, units integer, delivery_reference text, delivery_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.reject_purchase_delivery(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, units integer, delivery_reference text, delivery_reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.record_purchase_rejection(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, units integer, delivery_reference text, delivery_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; p inventory.purchase_orders%ROWTYPE; r inventory.purchase_delivery_rejections%ROWTYPE; received bigint;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR units IS NULL OR units<1 OR
  delivery_reference IS NULL OR char_length(delivery_reference) NOT BETWEEN 1 AND 120 OR
  delivery_reference<>btrim(delivery_reference) OR delivery_reference ~ '[[:cntrl:]]' OR
  delivery_reason IS NULL OR char_length(delivery_reason) NOT BETWEEN 1 AND 240 OR
  delivery_reason<>btrim(delivery_reason) OR delivery_reason ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO p FROM inventory.purchase_orders WHERE id=order_key AND store_id=target_store
  AND offer_id=target_offer AND stock_id=target_stock FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.purchase-rejection:'||request_key::text,0));
 SELECT * INTO r FROM inventory.purchase_delivery_rejections WHERE request_id=request_key;
 IF FOUND THEN
  IF (r.order_id,r.stock_id,r.actor_id,r.quantity,r.reference,r.reason) IS DISTINCT FROM
     (order_key,target_stock,actor,units,delivery_reference,delivery_reason) THEN RETURN '409'::jsonb; END IF;
 ELSE
  IF EXISTS(SELECT FROM inventory.purchase_delivery_rejections WHERE order_id=order_key AND reference=delivery_reference)
   OR EXISTS(SELECT FROM inventory.purchase_order_cancellations WHERE order_id=order_key) THEN RETURN '409'::jsonb; END IF;
  SELECT coalesce(sum(s.quantity),0) INTO received FROM inventory.purchase_order_receipts l
   JOIN inventory.stock_receipts s ON s.request_id=l.receipt_id WHERE l.order_id=order_key;
  IF units>p.quantity-received THEN RETURN '409'::jsonb; END IF;
  INSERT INTO inventory.purchase_delivery_rejections(request_id,order_id,stock_id,actor_id,quantity,reference,reason)
   VALUES(request_key,order_key,target_stock,actor,units,delivery_reference,delivery_reason) RETURNING * INTO r;
 END IF;
 RETURN inventory.purchase_rejection_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.record_purchase_rejection(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, units integer, delivery_reference text, delivery_reason text) FROM PUBLIC;
