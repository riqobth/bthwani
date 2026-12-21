-- +goose Up
CREATE TABLE inventory.purchase_delivery_rejections (
 request_id uuid PRIMARY KEY,
 order_id uuid NOT NULL REFERENCES inventory.purchase_orders(id),
 stock_id uuid NOT NULL REFERENCES inventory.stock(id),
 actor_id bigint NOT NULL,
 quantity integer NOT NULL CHECK(quantity>0),
 reference text NOT NULL CHECK(char_length(reference) BETWEEN 1 AND 120 AND reference=btrim(reference) AND reference !~ '[[:cntrl:]]'),
 reason text NOT NULL CHECK(char_length(reason) BETWEEN 1 AND 240 AND reason=btrim(reason) AND reason !~ '[[:cntrl:]]'),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(order_id,reference)
);
CREATE INDEX purchase_delivery_rejections_page ON inventory.purchase_delivery_rejections(order_id,recorded_at DESC,request_id DESC);
REVOKE ALL ON inventory.purchase_delivery_rejections FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_rejection_json(r inventory.purchase_delivery_rejections) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('requestId',r.request_id,'orderId',r.order_id,'stockId',r.stock_id,
  'quantity',r.quantity,'reference',r.reference,'reason',r.reason,'recordedAt',r.recorded_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_rejection_json(inventory.purchase_delivery_rejections) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.reject_purchase_delivery(subject uuid,target_store bigint,target_offer bigint,order_key uuid,
 request_key uuid,target_stock uuid,units integer,delivery_reference text,delivery_reason text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION inventory.reject_purchase_delivery(uuid,bigint,bigint,uuid,uuid,uuid,integer,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.reject_purchase_delivery(uuid,bigint,bigint,uuid,uuid,uuid,integer,text,text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_rejection_page(subject uuid,target_store bigint,target_offer bigint,order_key uuid,before_key uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION inventory.purchase_rejection_page(uuid,bigint,bigint,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.purchase_rejection_page(uuid,bigint,bigint,uuid,uuid) TO scope_runtime;
