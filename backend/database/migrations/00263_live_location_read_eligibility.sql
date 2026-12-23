-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.read_live_location(subject uuid,target bigint)
RETURNS TABLE(latitude double precision,longitude double precision,updated_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT l.latitude,l.longitude,l.updated_at
    FROM fulfillment.live_locations l
    JOIN fulfillment.location_sessions s ON s.order_id=l.order_id AND s.captain_id=l.captain_id
    JOIN fulfillment.captains c ON c.person_id=l.captain_id AND c.active
    JOIN fulfillment.deliveries d ON d.order_id=l.order_id AND d.captain_id=l.captain_id
    JOIN commerce.orders o ON o.id=d.order_id AND o.status='ready'
    JOIN identity.identity_links i ON i.person_id=o.customer_person_id AND i.provider_subject=subject
    WHERE l.order_id=target AND d.stage IN ('authorized','picked_up')
      AND s.started_at>statement_timestamp()-interval '12 hours'
      AND l.updated_at>statement_timestamp()-interval '90 seconds';
$$;
-- +goose StatementEnd
-- +goose Down
-- Forward recovery preserves the restricted read model.
