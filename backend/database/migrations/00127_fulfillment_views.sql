-- +goose Up
CREATE VIEW fulfillment.delivery_progress AS
 SELECT order_id,
        CASE
            WHEN ((stage = 'offered'::text) AND (offer_expires_at <= statement_timestamp())) THEN 'expired'::text
            ELSE stage
        END AS stage
   FROM fulfillment.deliveries
  WHERE (stage <> 'withdrawn'::text);

CREATE VIEW fulfillment.operator_delivery_monitor AS
 SELECT p.order_id,
    p.stage,
    d.captain_id
   FROM (fulfillment.delivery_progress p
     JOIN fulfillment.deliveries d ON ((d.order_id = p.order_id)));

CREATE VIEW fulfillment.captain_availability AS
 SELECT l.provider_subject,
    c.availability_revision,
    (GREATEST((0)::numeric, ceil(EXTRACT(epoch FROM (c.available_until - statement_timestamp())))))::bigint AS remaining_seconds
   FROM (fulfillment.captains c
     JOIN identity.identity_links l ON ((l.person_id = c.person_id)))
  WHERE c.active;
GRANT SELECT ON TABLE fulfillment.captain_availability TO scope_runtime;

CREATE VIEW fulfillment.captain_tasks AS
 SELECT l.provider_subject,
    o.id AS order_id,
    o.store_id,
    d.stage,
    o.revision
   FROM ((((((fulfillment.deliveries d
     JOIN commerce.orders o ON ((o.id = d.order_id)))
     JOIN merchants.store_owners so ON ((so.store_id = o.store_id)))
     JOIN merchants.merchants m ON ((m.id = so.merchant_id)))
     JOIN fulfillment.captains c ON (c.active))
     LEFT JOIN fulfillment.memberships ms ON (((ms.person_id = c.person_id) AND (ms.store_id = o.store_id) AND ms.active)))
     JOIN identity.identity_links l ON ((l.person_id = c.person_id)))
  WHERE ((o.status = 'ready'::text) AND ((c.person_id <> o.customer_person_id) AND (c.person_id <> m.person_id)) AND ((o.delivery_source = 'bthwani'::text) OR (ms.person_id IS NOT NULL) OR ((d.stage = 'picked_up'::text) AND (d.captain_id = c.person_id))) AND ((d.captain_id = c.person_id) OR ((d.stage = 'offered'::text) AND (m.state = 'active'::text) AND (d.offer_expires_at > statement_timestamp()) AND (c.available_until > statement_timestamp()) AND ((d.target_captain_id IS NULL) OR (d.target_captain_id = c.person_id)) AND (NOT (EXISTS ( SELECT 1
           FROM (fulfillment.vehicle_registry_selections sel
             JOIN fulfillment.registered_vehicle_holds h ON (((h.vehicle_id = sel.vehicle_id) AND (h.released_at IS NULL))))
          WHERE (sel.captain_person_id = c.person_id)))))));
GRANT SELECT ON TABLE fulfillment.captain_tasks TO scope_runtime;

CREATE VIEW fulfillment.captain_board AS
 SELECT t.provider_subject,
    t.order_id,
    t.store_id,
    t.stage,
    t.revision,
    COALESCE(d.handoff_code, ''::text) AS handoff_code,
    (COALESCE(ceil(EXTRACT(epoch FROM (d.offer_expires_at - statement_timestamp()))), (0)::numeric))::integer AS offer_seconds,
    o.delivery_service_area_id,
    o.delivery_city_name,
    o.delivery_service_area_name,
        CASE
            WHEN ((d.captain_id IS NOT NULL) AND (t.stage = ANY (ARRAY['assigned'::text, 'authorized'::text, 'picked_up'::text]))) THEN o.delivery_address
            ELSE NULL::text
        END AS delivery_address,
        CASE
            WHEN ((d.captain_id IS NOT NULL) AND (t.stage = ANY (ARRAY['assigned'::text, 'authorized'::text, 'picked_up'::text]))) THEN o.recipient_name
            ELSE NULL::text
        END AS recipient_name,
    o.delivery_source,
        CASE
            WHEN ((t.stage = ANY (ARRAY['assigned'::text, 'authorized'::text])) AND (d.captain_id IS NOT NULL)) THEN p.store_name
            ELSE NULL::text
        END AS pickup_store_name,
        CASE
            WHEN ((t.stage = ANY (ARRAY['assigned'::text, 'authorized'::text])) AND (d.captain_id IS NOT NULL)) THEN p.city
            ELSE NULL::text
        END AS pickup_city,
        CASE
            WHEN ((t.stage = ANY (ARRAY['assigned'::text, 'authorized'::text])) AND (d.captain_id IS NOT NULL)) THEN p.address
            ELSE NULL::text
        END AS pickup_address,
    ((t.stage = 'offered'::text) AND (d.target_captain_id IS NOT NULL)) AS targeted,
        CASE
            WHEN ((d.captain_id IS NOT NULL) AND (t.stage = ANY (ARRAY['assigned'::text, 'authorized'::text, 'picked_up'::text]))) THEN o.delivery_latitude
            ELSE NULL::double precision
        END AS delivery_latitude,
        CASE
            WHEN ((d.captain_id IS NOT NULL) AND (t.stage = ANY (ARRAY['assigned'::text, 'authorized'::text, 'picked_up'::text]))) THEN o.delivery_longitude
            ELSE NULL::double precision
        END AS delivery_longitude,
        CASE
            WHEN ((t.stage = 'offered'::text) AND (d.target_captain_id IS NOT NULL) AND (d.target_vehicle_id IS NOT NULL)) THEN jsonb_build_object('vehicleId', d.target_vehicle_id, 'selectionRevision', d.target_selection_revision, 'identityRevision', d.target_identity_revision)
            WHEN ((t.stage = ANY (ARRAY['assigned'::text, 'authorized'::text, 'picked_up'::text])) AND (r.id IS NOT NULL)) THEN jsonb_build_object('vehicleId', r.vehicle_id, 'selectionRevision', r.selection_revision, 'identityRevision', r.identity_revision)
            ELSE NULL::jsonb
        END AS vehicle_binding,
        CASE
            WHEN (t.stage = ANY (ARRAY['assigned'::text, 'authorized'::text, 'picked_up'::text])) THEN ( SELECT jsonb_build_object('vehicleType', (h.snapshot ->> 'vehicle_type'::text), 'plateNumber', (h.snapshot ->> 'plate_number'::text), 'makeModel', (h.snapshot ->> 'make_model'::text), 'color', (h.snapshot ->> 'color'::text)) AS jsonb_build_object
               FROM (fulfillment.vehicle_assignment_reservations vr
                 JOIN LATERAL ( SELECT vh.snapshot
                       FROM fulfillment.vehicle_registry_history vh
                      WHERE ((vh.vehicle_id = vr.vehicle_id) AND (((vh.snapshot ->> 'identity_revision'::text))::bigint = vr.identity_revision) AND (vh.recorded_at <= vr.created_at))
                      ORDER BY vh.revision DESC
                     LIMIT 1) h ON (true))
              WHERE ((vr.id = d.reservation_id) AND (vr.kind = 'store'::text) AND (vr.task_id = t.order_id)))
            ELSE NULL::jsonb
        END AS assigned_vehicle
   FROM ((((fulfillment.captain_tasks t
     JOIN fulfillment.deliveries d ON ((d.order_id = t.order_id)))
     JOIN commerce.orders o ON ((o.id = t.order_id)))
     LEFT JOIN fulfillment.vehicle_assignment_reservations r ON (((r.id = d.reservation_id) AND (r.kind = 'store'::text) AND (r.task_id = t.order_id) AND (r.captain_person_id = d.captain_id))))
     LEFT JOIN fulfillment.pickup_locations p ON ((p.order_id = t.order_id)));
GRANT SELECT ON TABLE fulfillment.captain_board TO scope_runtime;

CREATE VIEW fulfillment.captain_completed_missions AS
 SELECT l.provider_subject,
    d.order_id,
    o.store_id,
    e.recorded_at AS completed_at
   FROM ((((fulfillment.deliveries d
     JOIN fulfillment.captains c ON (((c.person_id = d.captain_id) AND c.active)))
     JOIN identity.identity_links l ON ((l.person_id = c.person_id)))
     JOIN commerce.orders o ON (((o.id = d.order_id) AND (o.status = 'completed'::text))))
     JOIN fulfillment.events e ON (((e.order_id = d.order_id) AND (e.action = 'receive'::text))))
  WHERE (d.stage = 'delivered'::text);
GRANT SELECT ON TABLE fulfillment.captain_completed_missions TO scope_runtime;

CREATE VIEW fulfillment.store_captains AS
 SELECT l.provider_subject,
    ms.store_id,
    ms.person_id,
    ms.active,
    c.active AS captain_active
   FROM (((((fulfillment.memberships ms
     JOIN fulfillment.captains c ON ((c.person_id = ms.person_id)))
     JOIN merchants.store_owners so ON ((so.store_id = ms.store_id)))
     JOIN merchants.merchants m ON (((m.id = so.merchant_id) AND (m.state = 'active'::text))))
     JOIN identity.identity_links l ON ((l.person_id = m.person_id)))
     JOIN identity.store_access_grants g ON (((g.store_id = ms.store_id) AND (g.person_id = m.person_id) AND (g.revoked_at IS NULL))));
GRANT SELECT ON TABLE fulfillment.store_captains TO scope_runtime;
