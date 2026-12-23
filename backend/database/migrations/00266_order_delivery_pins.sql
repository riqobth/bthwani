-- +goose Up
ALTER TABLE commerce.orders ADD COLUMN delivery_latitude double precision,
 ADD COLUMN delivery_longitude double precision,
 ADD CONSTRAINT order_delivery_pin_pair CHECK (
  (delivery_latitude IS NULL AND delivery_longitude IS NULL) OR
  (handover_method IS NOT NULL AND handover_method='delivery' AND delivery_latitude IS NOT NULL AND delivery_longitude IS NOT NULL
   AND delivery_latitude BETWEEN -90 AND 90 AND delivery_longitude BETWEEN -180 AND 180)
 );
-- +goose StatementBegin
CREATE FUNCTION commerce.create_order_with_pin(
 subject uuid,target_store bigint,request_key uuid,item_ids bigint[],quantities integer[],
 handover_method text,service_area_id bigint,delivery_address text,recipient_name text,
 requested_source text,pickup_branch uuid,pickup_revision bigint,coupon_code text,tender text,
 risk_confirmed boolean,lat double precision,lon double precision)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE existing bigint; result bigint; person bigint; old_lat double precision; old_lon double precision;
BEGIN
 IF (lat IS NULL)<>(lon IS NULL) OR
    (lat IS NOT NULL AND (handover_method IS DISTINCT FROM 'delivery' OR NOT (lat BETWEEN -90 AND 90 AND lon BETWEEN -180 AND 180))) THEN RETURN -2; END IF;
 SELECT l.person_id INTO person FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
 WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
 IF NOT FOUND THEN RETURN -4; END IF;
 existing:=commerce.customer_order_request(subject,request_key);
 IF existing>0 THEN
  SELECT o.delivery_latitude,o.delivery_longitude INTO old_lat,old_lon FROM commerce.orders o WHERE o.id=existing;
  IF old_lat IS DISTINCT FROM lat OR old_lon IS DISTINCT FROM lon THEN RETURN -1; END IF;
 END IF;
 result:=commerce.create_order_with_tender(subject,target_store,request_key,item_ids,quantities,handover_method,
  service_area_id,delivery_address,recipient_name,requested_source,pickup_branch,pickup_revision,coupon_code,tender,risk_confirmed);
 IF result>0 AND existing=0 AND lat IS NOT NULL THEN
  UPDATE commerce.orders SET delivery_latitude=lat,delivery_longitude=lon WHERE id=result;
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_with_pin(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text,text,uuid,bigint,text,text,boolean,double precision,double precision) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.create_order_with_pin(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text,text,uuid,bigint,text,text,boolean,double precision,double precision) TO scope_runtime;
CREATE OR REPLACE VIEW commerce.customer_orders AS
    SELECT l.provider_subject, o.id, o.store_id, o.status, o.currency, o.total_minor, o.revision,
           coalesce(d.stage,'')::text AS delivery_status,
           CASE
             WHEN o.total_minor = 0 THEN 'not_required'
             WHEN EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_release:' || o.id::text) THEN 'released'
             WHEN EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_settle:' || o.id::text) THEN 'settled'
             WHEN EXISTS (SELECT FROM finance.cod_custody WHERE order_id=o.id AND status='handed_over') THEN 'cash_handed_over'
             WHEN EXISTS (SELECT FROM finance.cod_custody WHERE order_id=o.id AND status='collected') THEN 'cash_collected'
             WHEN EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || o.id::text) THEN 'held'
             WHEN o.status IN ('pending','accepted','ready','completed') AND EXISTS (
                 SELECT FROM finance.order_tenders WHERE order_id=o.id AND mode='cash'
             ) THEN 'cash_due'
             ELSE 'unpaid'
           END AS payment_status,
           o.handover_method, o.delivery_service_area_id, o.delivery_city_name,
           o.delivery_service_area_name, o.delivery_address, o.recipient_name,
           o.delivery_source, pl.location AS pickup_location,
           CASE WHEN r.order_id IS NOT NULL THEN jsonb_build_object(
               'orderId',r.order_id,'reason',r.reason,'submittedAt',r.submitted_at,'acknowledgedAt',r.acknowledged_at) END AS after_delivery_review,
           (SELECT jsonb_agg(x.detail ORDER BY x.item_id) FROM commerce.return_inspection_projection x
            WHERE x.order_id=o.id) AS returned_items, o.delivery_latitude, o.delivery_longitude
    FROM commerce.orders o
    JOIN identity.identity_links l ON l.person_id = o.customer_person_id
    LEFT JOIN fulfillment.delivery_progress d ON d.order_id = o.id
    LEFT JOIN commerce.order_pickup_locations pl ON pl.order_id=o.id
    LEFT JOIN commerce.after_delivery_reviews r ON r.order_id=o.id;
CREATE OR REPLACE VIEW fulfillment.captain_board AS
    SELECT t.provider_subject,t.order_id,t.store_id,t.stage,t.revision,
      coalesce(d.handoff_code, '') AS handoff_code,
      coalesce(ceil(extract(epoch FROM d.offer_expires_at-statement_timestamp())),0)::integer AS offer_seconds,
      o.delivery_service_area_id,o.delivery_city_name,o.delivery_service_area_name,
      CASE WHEN d.captain_id IS NOT NULL AND t.stage IN ('assigned','authorized','picked_up')
           THEN o.delivery_address ELSE NULL::text END AS delivery_address,
      CASE WHEN d.captain_id IS NOT NULL AND t.stage IN ('assigned','authorized','picked_up')
           THEN o.recipient_name ELSE NULL::text END AS recipient_name,
      o.delivery_source,
      CASE WHEN t.stage IN ('assigned','authorized') AND d.captain_id IS NOT NULL
           THEN p.store_name END AS pickup_store_name,
      CASE WHEN t.stage IN ('assigned','authorized') AND d.captain_id IS NOT NULL
           THEN p.city END AS pickup_city,
      CASE WHEN t.stage IN ('assigned','authorized') AND d.captain_id IS NOT NULL
           THEN p.address END AS pickup_address,
      (t.stage = 'offered' AND d.target_captain_id IS NOT NULL) AS targeted,
      CASE WHEN d.captain_id IS NOT NULL AND t.stage IN ('assigned','authorized','picked_up')
           THEN o.delivery_latitude END AS delivery_latitude,
      CASE WHEN d.captain_id IS NOT NULL AND t.stage IN ('assigned','authorized','picked_up')
           THEN o.delivery_longitude END AS delivery_longitude
    FROM fulfillment.captain_tasks t
    JOIN fulfillment.deliveries d ON d.order_id=t.order_id
    JOIN commerce.orders o ON o.id=t.order_id
    LEFT JOIN fulfillment.pickup_locations p ON p.order_id=t.order_id;
-- +goose Down
-- Forward recovery preserves order destination snapshots.
