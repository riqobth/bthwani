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

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT
  inventory.measured_purchase_matches(target_store,target_offer,kind,order_key,target_stock)
 THEN RETURN '404'::jsonb; END IF;
 IF code IS NULL THEN
  IF expiry IS NOT NULL THEN RETURN '400'::jsonb; END IF;
  result:=inventory.apply_purchase_order_receipt(subject,target_store,target_offer,order_key,request_key,
    target_stock,branch,units,delivery_reference);
  IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN RETURN result; END IF;
  RETURN jsonb_build_object('receipt',result,'lot',NULL);
 END IF;
 RETURN inventory.apply_purchase_lot_receipt(subject,target_store,target_offer,order_key,request_key,
   target_stock,branch,units,delivery_reference,code,expiry);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.receive_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_purchase_lot(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.apply_purchase_lot_receipt(subject,target_store,target_offer,order_key,request_key,target_stock,branch,units,delivery_reference,code,expiry);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_purchase_lot(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.receive_purchase_lot(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.apply_purchase_lot_receipt(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE prior inventory.purchase_receipt_lots%ROWTYPE; receipt jsonb; l inventory.purchase_receipt_lots%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF code IS NULL OR char_length(code) NOT BETWEEN 1 AND 80 OR code<>btrim(code) OR code ~ '[[:cntrl:]]' OR
  (expiry IS NOT NULL AND expiry NOT BETWEEN DATE '1900-01-01' AND DATE '2090-12-31') THEN RETURN '400'::jsonb; END IF;
 PERFORM 1 FROM inventory.purchase_orders WHERE id=order_key AND store_id=target_store
  AND offer_id=target_offer AND stock_id=target_stock FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.receipt:'||request_key::text,0));
 SELECT * INTO prior FROM inventory.purchase_receipt_lots WHERE receipt_id=request_key;
 IF FOUND THEN
  IF (prior.store_id,prior.stock_id,prior.lot_code,prior.expires_on)
   IS DISTINCT FROM (target_store,target_stock,code,expiry) THEN RETURN '409'::jsonb; END IF;
 ELSE
  IF EXISTS(SELECT FROM inventory.stock_receipts WHERE request_id=request_key) THEN RETURN '409'::jsonb; END IF;
  IF expiry IS NOT NULL AND expiry<timezone('Asia/Aden',clock_timestamp())::date THEN RETURN '409'::jsonb; END IF;
 END IF;
 PERFORM 1 FROM inventory.stock WHERE id=target_stock FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF EXISTS(SELECT FROM inventory.purchase_receipt_lots WHERE store_id=target_store AND stock_id=target_stock
  AND lot_code=code AND expires_on IS DISTINCT FROM expiry) THEN RETURN '409'::jsonb; END IF;
 IF EXISTS(SELECT FROM inventory.stock_lots sl WHERE sl.root_stock_id=target_stock
  AND sl.code=apply_purchase_lot_receipt.code AND sl.expires_on IS DISTINCT FROM expiry) THEN RETURN '409'::jsonb; END IF;
 receipt:=inventory.receive_purchase_order_base(subject,target_store,target_offer,order_key,request_key,target_stock,branch,units,delivery_reference);
 IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RETURN receipt; END IF;
 IF prior.receipt_id IS NULL THEN
  INSERT INTO inventory.purchase_receipt_lots VALUES(request_key,target_store,target_stock,code,expiry) RETURNING * INTO l;
 ELSE l:=prior; END IF;
 RETURN jsonb_build_object('receipt',receipt,'lot',inventory.purchase_lot_json(l));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.apply_purchase_lot_receipt(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.apply_purchase_order_receipt(subject,target_store,target_offer,order_key,request_key,target_stock,branch,units,delivery_reference);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.receive_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_purchase_order_base(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
  receipt:=inventory.apply_stock_receipt(subject,target_store,target_offer,request_key,target_stock,units,delivery_reference);
 ELSE
  receipt:=inventory.apply_branch_stock_receipt(subject,target_store,target_offer,request_key,target_stock,branch,units,delivery_reference);
 END IF;
 IF jsonb_typeof(receipt)<>'object' THEN RETURN receipt; END IF;
 IF linked IS NULL THEN INSERT INTO inventory.purchase_order_receipts VALUES(request_key,order_key); END IF;
 RETURN receipt;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_purchase_order_base(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) FROM PUBLIC;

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
