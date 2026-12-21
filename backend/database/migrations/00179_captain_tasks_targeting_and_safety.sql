-- +goose Up
-- Filter unaccepted offers in fulfillment.captain_tasks so:
-- 1) Targeted offers (target_captain_id IS NOT NULL) are visible only to the selected Captain.
-- 2) Captains with an active vehicle safety hold do not see unaccepted offers,
--    while keeping already-assigned tasks (d.captain_id = c.person_id) visible.
CREATE OR REPLACE VIEW fulfillment.captain_tasks AS
    SELECT l.provider_subject, o.id AS order_id, o.store_id, d.stage, o.revision
    FROM fulfillment.deliveries d
    JOIN commerce.orders o ON o.id = d.order_id
    JOIN merchants.store_owners so ON so.store_id = o.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id
    JOIN fulfillment.captains c ON c.active
    LEFT JOIN fulfillment.memberships ms ON ms.person_id = c.person_id
        AND ms.store_id = o.store_id AND ms.active
    JOIN identity.identity_links l ON l.person_id = c.person_id
    WHERE o.status = 'ready' AND c.person_id NOT IN (o.customer_person_id, m.person_id)
      AND (o.delivery_source = 'bthwani' OR ms.person_id IS NOT NULL
           OR (d.stage = 'picked_up' AND d.captain_id = c.person_id))
      AND (d.captain_id = c.person_id OR
          (d.stage = 'offered' AND m.state = 'active'
           AND d.offer_expires_at > statement_timestamp()
           AND c.available_until > statement_timestamp()
           AND (d.target_captain_id IS NULL OR d.target_captain_id = c.person_id)
           AND NOT EXISTS (
               SELECT 1 FROM fulfillment.vehicle_safety_holds h
               WHERE h.captain_person_id = c.person_id AND h.released_at IS NULL
           )));

-- +goose Down
-- Forward recovery preserves targeted-offer and safety-hold visibility isolation.
