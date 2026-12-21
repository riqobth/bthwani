-- +goose Up
-- Read-only review of the actual lots held for a Store order. Expiry does not
-- cancel an order, release its reservation, or authorize delivery.
-- +goose StatementBegin
CREATE FUNCTION inventory.owner_order_stock_review(subject uuid, target_store bigint, target_order bigint, after_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE lots jsonb; next_id uuid;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS (
  SELECT FROM commerce.orders o WHERE o.id=target_order AND o.store_id=target_store
 ) THEN RETURN '404'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('lotId',id,'code',code,'unit',unit,
  'expiresOn',to_char(expires_on,'YYYY-MM-DD'),'quantity',quantity) ORDER BY id),'[]'::jsonb)
 INTO lots FROM (
  SELECT l.id,l.code,l.unit,l.expires_on,sum((entry->>'quantity')::bigint) AS quantity FROM inventory.reservations r
  JOIN inventory.reservation_lot_allocations a ON a.order_id=r.order_id AND a.stock_id=r.stock_id
  CROSS JOIN LATERAL jsonb_array_elements(a.lots) entry
  JOIN inventory.stock_lots l ON l.id=(entry->>'lotId')::uuid
  WHERE r.order_id=target_order AND r.state='held'
    AND (entry->>'quantity')::integer>0
    AND l.expires_on<timezone('Asia/Aden',statement_timestamp())::date
    AND (after_id IS NULL OR l.id>after_id)
  GROUP BY l.id,l.code,l.unit,l.expires_on ORDER BY l.id LIMIT 101
 ) held;
 IF jsonb_array_length(lots)>100 THEN
  lots:=lots-100;
  next_id:=(lots->99->>'lotId')::uuid;
 END IF;
 RETURN jsonb_build_object('orderId',target_order,'lots',lots,'next',next_id);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.owner_order_stock_review(uuid,bigint,bigint,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.owner_order_stock_review(uuid,bigint,bigint,uuid) TO scope_runtime;

-- +goose Down
-- Forward recovery preserves the read-only review contract.
