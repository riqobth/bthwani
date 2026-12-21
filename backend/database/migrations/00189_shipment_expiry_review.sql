-- +goose Up
-- Only recorded quantities still in transit are included in this read.
-- +goose StatementBegin
CREATE FUNCTION inventory.owner_shipment_expiry_review(subject uuid,target_store bigint,target_offer bigint,
 shipment uuid,after_id uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE lots jsonb; next_id uuid;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS(
  SELECT FROM inventory.stock_shipments s WHERE s.id=shipment AND s.store_id=target_store AND s.offer_id=target_offer
 ) THEN RETURN '404'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('lotId',id,'code',code,'unit',unit,
  'expiresOn',to_char(expires_on,'YYYY-MM-DD'),'quantity',quantity) ORDER BY id),'[]'::jsonb)
 INTO lots FROM (
  SELECT l.id,l.code,l.unit,l.expires_on,b.quantity FROM inventory.shipment_lot_balances b
  JOIN inventory.stock_lots l ON l.id=b.lot_id
  WHERE b.shipment_id=shipment AND b.quantity>0
   AND l.expires_on<timezone('Asia/Aden',statement_timestamp())::date
   AND (after_id IS NULL OR l.id>after_id)
  ORDER BY l.id LIMIT 101
 ) page;
 IF jsonb_array_length(lots)>100 THEN
  lots:=lots-100;
  next_id:=(lots->99->>'lotId')::uuid;
 END IF;
 RETURN jsonb_build_object('shipmentId',shipment,'lots',lots,'next',next_id);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.owner_shipment_expiry_review(uuid,bigint,bigint,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.owner_shipment_expiry_review(uuid,bigint,bigint,uuid,uuid) TO scope_runtime;
-- +goose Down
-- Forward recovery preserves the read contract.
