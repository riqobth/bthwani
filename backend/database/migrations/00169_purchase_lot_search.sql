-- +goose Up
CREATE INDEX purchase_lot_store_code ON inventory.purchase_receipt_lots(store_id,lot_code,receipt_id);

-- Search recorded purchase receipts. Quantities describe receipts, not current stock.
-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_lot_search(subject uuid,target_store bigint,code text,before_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE boundary inventory.stock_receipts%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF code IS NULL OR char_length(code) NOT BETWEEN 1 AND 80 OR code<>btrim(code) OR code ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 IF before_id IS NOT NULL THEN
  SELECT r.* INTO boundary FROM inventory.stock_receipts r
   JOIN inventory.purchase_receipt_lots l ON l.receipt_id=r.request_id
   WHERE r.request_id=before_id AND l.store_id=target_store AND l.lot_code=code;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 END IF;
 RETURN coalesce((SELECT jsonb_agg(inventory.purchase_lot_json(l) ORDER BY r.recorded_at DESC,r.request_id DESC)
  FROM (SELECT x.* FROM inventory.purchase_receipt_lots x JOIN inventory.stock_receipts y ON y.request_id=x.receipt_id
   WHERE x.store_id=target_store AND x.lot_code=code AND
    (before_id IS NULL OR (y.recorded_at,y.request_id)<(boundary.recorded_at,boundary.request_id))
   ORDER BY y.recorded_at DESC,y.request_id DESC LIMIT 100) l
   JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_lot_search(uuid,bigint,text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.purchase_lot_search(uuid,bigint,text,uuid) TO scope_runtime;

-- +goose Down
-- Preserve historical receipt evidence through forward recovery.
