-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_receipt_page(subject uuid,target_store bigint,target_offer bigint,
 order_key uuid,before_key uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION inventory.purchase_receipt_page(uuid,bigint,bigint,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.purchase_receipt_page(uuid,bigint,bigint,uuid,uuid) TO scope_runtime;
-- +goose Down
-- Preserve recorded purchase and stock evidence through forward recovery.
