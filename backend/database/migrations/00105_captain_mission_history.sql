-- +goose Up
CREATE INDEX completed_captain_deliveries ON fulfillment.deliveries(captain_id,order_id DESC)
    WHERE stage='delivered';

CREATE VIEW fulfillment.captain_completed_missions AS
    SELECT l.provider_subject,d.order_id,o.store_id,e.recorded_at AS completed_at
    FROM fulfillment.deliveries d
    JOIN fulfillment.captains c ON c.person_id=d.captain_id AND c.active
    JOIN identity.identity_links l ON l.person_id=c.person_id
    JOIN commerce.orders o ON o.id=d.order_id AND o.status='completed'
    JOIN fulfillment.events e ON e.order_id=d.order_id AND e.action='receive'
    WHERE d.stage='delivered';
GRANT SELECT ON fulfillment.captain_completed_missions TO scope_runtime;

-- +goose Down
-- Forward recovery preserves completed delivery history.
