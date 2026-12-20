-- +goose Up
-- Receipt stock_id can identify a branch balance. The lot retains the
-- catalogue stock identity used by the purchase command.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.purchase_lot_json(l inventory.purchase_receipt_lots) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('requestId',r.request_id,'orderId',p.order_id,'itemId',r.offer_id,'stockId',l.stock_id,
 'lotCode',l.lot_code,'expiresOn',to_char(l.expires_on,'YYYY-MM-DD'),'quantity',r.quantity,'reference',r.reference,
 'branchId',r.receipt->'branchId','recordedAt',r.recorded_at)
 FROM inventory.stock_receipts r JOIN inventory.purchase_order_receipts p ON p.receipt_id=r.request_id
 WHERE r.request_id=l.receipt_id;
$$;
-- +goose StatementEnd
-- +goose Down
-- Preserve receipt identity through forward recovery.
