-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION inventory.cancel_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, units integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT
  inventory.measured_purchase_matches(target_store,target_offer,kind,order_key,target_stock)
 THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.cancel_purchase_order_record(subject,target_store,target_offer,order_key,request_key,target_stock,units);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.cancel_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, units integer) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.cancel_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, units integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.cancel_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, expected_units integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.cancel_purchase_order_record(subject,target_store,target_offer,order_key,request_key,target_stock,expected_units);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.cancel_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, expected_units integer) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.cancel_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, expected_units integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.cancel_purchase_order_record(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, expected_units integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION inventory.cancel_purchase_order_record(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, expected_units integer) FROM PUBLIC;
