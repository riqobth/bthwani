-- +goose Up
-- Expose whether an open offer on fulfillment.captain_board was explicitly
-- targeted by the Merchant so the Captain UI can show an explicit decline control
-- only for targeted offers. Automatic offers omit the flag at the HTTP boundary.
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
      (t.stage = 'offered' AND d.target_captain_id IS NOT NULL) AS targeted
    FROM fulfillment.captain_tasks t
    JOIN fulfillment.deliveries d ON d.order_id=t.order_id
    JOIN commerce.orders o ON o.id=t.order_id
    LEFT JOIN fulfillment.pickup_locations p ON p.order_id=t.order_id;

-- +goose Down
-- Forward recovery preserves dispatch snapshots and compatible projections.
