-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.purchase_batch_json(b inventory.purchase_batches,progress boolean) RETURNS jsonb
LANGUAGE sql VOLATILE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',b.id,'requestId',b.request_id,'storeId',b.store_id,
 'supplierId',b.supplier_id,'supplier',b.supplier_name,'lines',coalesce((
  SELECT jsonb_agg(jsonb_build_object('orderId',p.id,'itemId',p.offer_id,'stockId',p.stock_id,
   'quantity',p.quantity,'unit',p.unit,'received',CASE WHEN progress THEN coalesce((
    SELECT sum(r.quantity) FROM inventory.purchase_order_receipts l
    JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id WHERE l.order_id=p.id),0) ELSE 0 END,
   'cancelled',CASE WHEN progress THEN coalesce((SELECT c.quantity FROM inventory.purchase_order_cancellations c WHERE c.order_id=p.id),0) ELSE 0 END)
   ORDER BY p.offer_id)
  FROM inventory.purchase_batch_lines l JOIN inventory.purchase_orders p ON p.id=l.order_id WHERE l.batch_id=b.id
 ),'[]'::jsonb));
$$;
-- +goose StatementEnd
