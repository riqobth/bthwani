-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_receipt_history(subject uuid, target_store bigint, target_offer bigint, order_key uuid, before_key uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE boundary inventory.stock_receipts%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS
  (SELECT FROM inventory.purchase_orders WHERE id=order_key AND store_id=target_store AND offer_id=target_offer)
 THEN RETURN '404'::jsonb; END IF;
 IF before_key IS NOT NULL THEN
  SELECT r.* INTO boundary FROM inventory.purchase_order_receipts l JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id
   WHERE l.order_id=order_key AND r.request_id=before_key AND r.store_id=target_store AND r.offer_id=target_offer;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 END IF;
 RETURN coalesce((SELECT jsonb_agg(entry ORDER BY recorded_at DESC,request_id DESC) FROM (
  SELECT r.recorded_at,r.request_id,jsonb_build_object('orderId',order_key,'requestId',r.request_id,
   'storeId',r.store_id,'itemId',r.offer_id,'stockId',r.receipt->'stockId',
   'quantity',r.quantity,'reference',r.reference,'unit',r.receipt->'unit',
   'branchId',r.receipt->'branchId','branchName',branch.name,'lotCode',lot.lot_code,'expiresOn',to_char(lot.expires_on,'YYYY-MM-DD'),
   'recordedAt',r.recorded_at) entry
  FROM inventory.purchase_order_receipts link JOIN inventory.stock_receipts r ON r.request_id=link.receipt_id
  LEFT JOIN inventory.purchase_receipt_lots lot ON lot.receipt_id=r.request_id
  LEFT JOIN merchants.store_branches branch ON branch.store_id=r.store_id AND branch.id=(r.receipt->>'branchId')::uuid
  WHERE link.order_id=order_key AND r.store_id=target_store AND r.offer_id=target_offer
   AND (before_key IS NULL OR (r.recorded_at,r.request_id)<(boundary.recorded_at,boundary.request_id))
  ORDER BY r.recorded_at DESC,r.request_id DESC LIMIT 100
 ) page),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_receipt_history(subject uuid, target_store bigint, target_offer bigint, order_key uuid, before_key uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_receipt_page(subject uuid, target_store bigint, target_offer bigint, order_key uuid, before_key uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR inventory.is_variable_offer(target_store,target_offer)
 THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.purchase_receipt_history(subject,target_store,target_offer,order_key,before_key);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_receipt_page(subject uuid, target_store bigint, target_offer bigint, order_key uuid, before_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.purchase_receipt_page(subject uuid, target_store bigint, target_offer bigint, order_key uuid, before_key uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_rejection_history(subject uuid, target_store bigint, target_offer bigint, order_key uuid, before_key uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE boundary inventory.purchase_delivery_rejections%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS
  (SELECT FROM inventory.purchase_orders WHERE id=order_key AND store_id=target_store AND offer_id=target_offer)
  THEN RETURN '404'::jsonb; END IF;
 IF before_key IS NOT NULL THEN
  SELECT * INTO boundary FROM inventory.purchase_delivery_rejections WHERE request_id=before_key AND order_id=order_key;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 END IF;
 RETURN coalesce((SELECT jsonb_agg(inventory.purchase_rejection_json(r::inventory.purchase_delivery_rejections)
  ORDER BY r.recorded_at DESC,r.request_id DESC) FROM (
   SELECT * FROM inventory.purchase_delivery_rejections WHERE order_id=order_key AND
   (before_key IS NULL OR (recorded_at,request_id)<(boundary.recorded_at,boundary.request_id))
   ORDER BY recorded_at DESC,request_id DESC LIMIT 100
  ) r),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_rejection_history(subject uuid, target_store bigint, target_offer bigint, order_key uuid, before_key uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_rejection_json(r inventory.purchase_delivery_rejections) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('requestId',r.request_id,'orderId',r.order_id,'stockId',r.stock_id,
  'quantity',r.quantity,'reference',r.reference,'reason',r.reason,'recordedAt',r.recorded_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_rejection_json(r inventory.purchase_delivery_rejections) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_rejection_page(subject uuid, target_store bigint, target_offer bigint, order_key uuid, before_key uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR inventory.is_variable_offer(target_store,target_offer)
 THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.purchase_rejection_history(subject,target_store,target_offer,order_key,before_key);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_rejection_page(subject uuid, target_store bigint, target_offer bigint, order_key uuid, before_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.purchase_rejection_page(subject uuid, target_store bigint, target_offer bigint, order_key uuid, before_key uuid) TO scope_runtime;
