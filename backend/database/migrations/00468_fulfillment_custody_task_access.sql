-- +goose Up
-- A suspended Captain may see only their own held, physically picked-up order.
-- The normal active-Captain eligibility and offer checks remain in force.
CREATE OR REPLACE VIEW fulfillment.captain_tasks AS
 SELECT l.provider_subject,o.id AS order_id,o.store_id,d.stage,o.revision
 FROM fulfillment.deliveries d
 JOIN commerce.orders o ON o.id=d.order_id
 JOIN merchants.store_owners so ON so.store_id=o.store_id
 JOIN merchants.merchants m ON m.id=so.merchant_id
 JOIN fulfillment.captains c ON c.active OR
  (d.stage='picked_up' AND d.captain_id=c.person_id AND coalesce(
   (SELECT h.action='hold' FROM commerce.order_safety_commands h WHERE h.order_id=o.id ORDER BY h.version DESC LIMIT 1),false))
 LEFT JOIN fulfillment.memberships ms ON ms.person_id=c.person_id AND ms.store_id=o.store_id AND ms.active
 JOIN identity.identity_links l ON l.person_id=c.person_id
 WHERE o.status='ready' AND c.person_id<>o.customer_person_id AND c.person_id<>m.person_id
 AND (o.delivery_source='bthwani' OR ms.person_id IS NOT NULL OR (d.stage='picked_up' AND d.captain_id=c.person_id))
 AND (d.captain_id=c.person_id OR
  (c.active AND d.stage='offered' AND m.state='active' AND d.offer_expires_at>statement_timestamp()
   AND c.available_until>statement_timestamp() AND fulfillment.captain_shift_allows_assignment(c.person_id)
   AND (d.target_captain_id IS NULL OR d.target_captain_id=c.person_id)
   AND NOT EXISTS(SELECT FROM fulfillment.vehicle_registry_selections sel
     JOIN fulfillment.registered_vehicle_holds h ON h.vehicle_id=sel.vehicle_id AND h.released_at IS NULL
     WHERE sel.captain_person_id=c.person_id)));
