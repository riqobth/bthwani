-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION inventory.measured_purchase_matches(target_store bigint, target_offer bigint, kind text, order_key uuid, target_stock uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
 SELECT EXISTS(SELECT FROM inventory.purchase_orders p
  JOIN inventory.variable_sale_units v ON v.stock_id=p.stock_id AND v.kind=p.measured_kind
  WHERE p.id=order_key AND p.store_id=target_store AND p.offer_id=target_offer
    AND p.stock_id=target_stock AND p.measured_kind=$3);
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.measured_purchase_matches(target_store bigint, target_offer bigint, kind text, order_key uuid, target_stock uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.apply_purchase_order_receipt(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION inventory.apply_purchase_order_receipt(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) FROM PUBLIC;
