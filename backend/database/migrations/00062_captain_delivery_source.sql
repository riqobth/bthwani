-- +goose Up
-- Expose coarse delivery area on offered Captain tasks and full destination
-- only while a Captain holds an active assignment or custody.
CREATE OR REPLACE VIEW fulfillment.captain_board AS
    SELECT t.provider_subject,
           t.order_id,
           t.store_id,
           t.stage,
           t.revision,
           coalesce(d.handoff_code, '') AS handoff_code,
           coalesce(ceil(extract(epoch FROM d.offer_expires_at - statement_timestamp())), 0)::integer AS offer_seconds,
           o.delivery_service_area_id,
           o.delivery_city_name,
           o.delivery_service_area_name,
           CASE
               WHEN d.captain_id IS NOT NULL AND t.stage IN ('assigned', 'authorized', 'picked_up')
               THEN o.delivery_address
               ELSE NULL::text
           END AS delivery_address,
           CASE
               WHEN d.captain_id IS NOT NULL AND t.stage IN ('assigned', 'authorized', 'picked_up')
               THEN o.recipient_name
               ELSE NULL::text
           END AS recipient_name,
           o.delivery_source
    FROM fulfillment.captain_tasks t
    JOIN fulfillment.deliveries d ON d.order_id = t.order_id
    JOIN commerce.orders o ON o.id = t.order_id;

-- +goose Down
-- Retain the additive projection for compatible older readers.
