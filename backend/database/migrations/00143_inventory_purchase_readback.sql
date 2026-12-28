-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION inventory.measured_purchase_page(subject uuid, target_store bigint, target_offer bigint, kind text, view_name text, order_key uuid, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS(
  SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=measured_purchase_page.kind)
 THEN RETURN '404'::jsonb; END IF;
 CASE view_name
  WHEN 'orders' THEN RETURN inventory.purchase_order_history(subject,target_store,target_offer,before_id);
  WHEN 'lots' THEN RETURN inventory.purchase_lot_history(subject,target_store,target_offer,before_id);
  WHEN 'receipts' THEN
   IF NOT EXISTS(SELECT FROM inventory.purchase_orders p WHERE p.id=order_key AND p.store_id=target_store
     AND p.offer_id=target_offer AND p.measured_kind=measured_purchase_page.kind)
   THEN RETURN '404'::jsonb; END IF;
   RETURN inventory.purchase_receipt_history(subject,target_store,target_offer,order_key,before_id);
  WHEN 'rejections' THEN
   IF NOT EXISTS(SELECT FROM inventory.purchase_orders p WHERE p.id=order_key AND p.store_id=target_store
     AND p.offer_id=target_offer AND p.measured_kind=measured_purchase_page.kind)
   THEN RETURN '404'::jsonb; END IF;
   RETURN inventory.purchase_rejection_history(subject,target_store,target_offer,order_key,before_id);
  ELSE RETURN '400'::jsonb;
 END CASE;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.measured_purchase_page(subject uuid, target_store bigint, target_offer bigint, kind text, view_name text, order_key uuid, before_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.measured_purchase_page(subject uuid, target_store bigint, target_offer bigint, kind text, view_name text, order_key uuid, before_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_batch_json(b inventory.purchase_batches, progress boolean) RETURNS jsonb
    LANGUAGE sql
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION inventory.purchase_batch_json(b inventory.purchase_batches, progress boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_batch_page(subject uuid, target_store bigint, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE boundary inventory.purchase_batches%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF before_id IS NOT NULL THEN
  SELECT * INTO boundary FROM inventory.purchase_batches WHERE id=before_id AND store_id=target_store;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 END IF;
 RETURN coalesce((SELECT jsonb_agg(inventory.purchase_batch_json(r::inventory.purchase_batches,true) ORDER BY r.created_at DESC,r.id DESC)
  FROM (SELECT * FROM inventory.purchase_batches WHERE store_id=target_store AND
   (before_id IS NULL OR (created_at,id)<(boundary.created_at,boundary.id))
   ORDER BY created_at DESC,id DESC LIMIT 50) r),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_batch_page(subject uuid, target_store bigint, before_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.purchase_batch_page(subject uuid, target_store bigint, before_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_order_history(subject uuid, target_store bigint, target_offer bigint, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb; boundary inventory.purchase_orders%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS
 (SELECT FROM catalog.store_items WHERE id=target_offer AND store_id=target_store) THEN RETURN '404'::jsonb; END IF;
 IF before_id IS NOT NULL THEN
  SELECT * INTO boundary FROM inventory.purchase_orders WHERE id=before_id AND store_id=target_store AND offer_id=target_offer;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 END IF;
 SELECT coalesce(jsonb_agg(row_data ORDER BY created_at DESC,id DESC),'[]'::jsonb) INTO result FROM (
  SELECT p.id,p.created_at,jsonb_build_object('id',p.id,'requestId',p.request_id,'storeId',p.store_id,
  'itemId',p.offer_id,'stockId',p.stock_id,'supplier',p.supplier,'quantity',p.quantity,'unit',p.unit,
  'cancelled',coalesce((SELECT c.quantity FROM inventory.purchase_order_cancellations c WHERE c.order_id=p.id),0),
  'received',coalesce((SELECT sum(r.quantity) FROM inventory.purchase_order_receipts l
   JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id WHERE l.order_id=p.id),0)) || CASE WHEN p.supplier_id IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('supplierId',p.supplier_id) END row_data
  FROM inventory.purchase_orders p JOIN inventory.stock s ON s.id=p.stock_id
  WHERE p.store_id=target_store AND p.offer_id=target_offer
   AND (before_id IS NULL OR (p.created_at,p.id)<(boundary.created_at,boundary.id))
  ORDER BY p.created_at DESC,p.id DESC LIMIT 100
 ) rows;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_order_history(subject uuid, target_store bigint, target_offer bigint, before_id uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_order_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR inventory.is_variable_offer(target_store,target_offer)
 THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.purchase_order_history(subject,target_store,target_offer,before_id);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_order_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.purchase_order_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) TO scope_runtime;
