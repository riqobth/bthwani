-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_lot_history(subject uuid, target_store bigint, target_offer bigint, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE boundary inventory.stock_receipts%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS
  (SELECT FROM catalog.store_items WHERE id=target_offer AND store_id=target_store) THEN RETURN '404'::jsonb; END IF;
 IF before_id IS NOT NULL THEN
  SELECT * INTO boundary FROM inventory.stock_receipts WHERE request_id=before_id AND store_id=target_store AND offer_id=target_offer;
  IF NOT FOUND OR NOT EXISTS(SELECT FROM inventory.purchase_receipt_lots WHERE receipt_id=before_id) THEN RETURN '404'::jsonb; END IF;
 END IF;
 RETURN coalesce((SELECT jsonb_agg(inventory.purchase_lot_json(l) ORDER BY r.recorded_at DESC,r.request_id DESC)
  FROM (SELECT x.* FROM inventory.purchase_receipt_lots x JOIN inventory.stock_receipts y ON y.request_id=x.receipt_id
   WHERE y.store_id=target_store AND y.offer_id=target_offer AND
    (before_id IS NULL OR (y.recorded_at,y.request_id)<(boundary.recorded_at,boundary.request_id))
   ORDER BY y.recorded_at DESC,y.request_id DESC LIMIT 100) l
  JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_lot_history(subject uuid, target_store bigint, target_offer bigint, before_id uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_lot_json(l inventory.purchase_receipt_lots) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('requestId',r.request_id,'orderId',p.order_id,'itemId',r.offer_id,'stockId',l.stock_id,
 'lotCode',l.lot_code,'expiresOn',to_char(l.expires_on,'YYYY-MM-DD'),'quantity',r.quantity,'reference',r.reference,
 'branchId',r.receipt->'branchId','recordedAt',r.recorded_at)
 FROM inventory.stock_receipts r JOIN inventory.purchase_order_receipts p ON p.receipt_id=r.request_id
 WHERE r.request_id=l.receipt_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_lot_json(l inventory.purchase_receipt_lots) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_lot_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR inventory.is_variable_offer(target_store,target_offer)
 THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.purchase_lot_history(subject,target_store,target_offer,before_id);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_lot_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.purchase_lot_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_lot_search(subject uuid, target_store bigint, code text, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE boundary inventory.stock_receipts%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF code IS NULL OR char_length(code) NOT BETWEEN 1 AND 80 OR code<>btrim(code) OR code ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 IF before_id IS NOT NULL THEN
  SELECT r.* INTO boundary FROM inventory.stock_receipts r
   JOIN inventory.purchase_receipt_lots l ON l.receipt_id=r.request_id
   JOIN inventory.purchase_order_receipts pr ON pr.receipt_id=r.request_id
   JOIN inventory.purchase_orders p ON p.id=pr.order_id AND p.measured_kind IS NULL
   WHERE r.request_id=before_id AND l.store_id=target_store AND l.lot_code=code;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 END IF;
 RETURN coalesce((SELECT jsonb_agg(inventory.purchase_lot_json(l) ORDER BY r.recorded_at DESC,r.request_id DESC)
  FROM (SELECT x.* FROM inventory.purchase_receipt_lots x JOIN inventory.stock_receipts y ON y.request_id=x.receipt_id
   JOIN inventory.purchase_order_receipts pr ON pr.receipt_id=x.receipt_id
   JOIN inventory.purchase_orders p ON p.id=pr.order_id AND p.measured_kind IS NULL
   WHERE x.store_id=target_store AND x.lot_code=code AND
    (before_id IS NULL OR (y.recorded_at,y.request_id)<(boundary.recorded_at,boundary.request_id))
   ORDER BY y.recorded_at DESC,y.request_id DESC LIMIT 100) l
   JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_lot_search(subject uuid, target_store bigint, code text, before_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.purchase_lot_search(subject uuid, target_store bigint, code text, before_id uuid) TO scope_runtime;
