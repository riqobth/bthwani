-- +goose Up
-- The dispatch board consumes the latest accepted Commerce schedule.
CREATE OR REPLACE VIEW fulfillment.captain_board AS
 SELECT t.provider_subject,
    t.order_id,
    t.store_id,
    t.stage,
    t.revision,
    CASE WHEN t.stage='picked_up' AND coalesce((SELECT h.action='hold' FROM commerce.order_safety_commands h WHERE h.order_id=t.order_id ORDER BY h.version DESC LIMIT 1),false) THEN ''::text ELSE COALESCE(d.handoff_code, ''::text) END AS handoff_code,
    (COALESCE(ceil(EXTRACT(epoch FROM (d.offer_expires_at - statement_timestamp()))), (0)::numeric))::integer AS offer_seconds,
    o.delivery_service_area_id,
    o.delivery_city_name,
    o.delivery_service_area_name,
        CASE
            WHEN ((d.captain_id IS NOT NULL) AND (t.stage = ANY (ARRAY['assigned'::text, 'authorized'::text, 'picked_up'::text])) AND NOT (t.stage='picked_up' AND coalesce((SELECT h.action='hold' FROM commerce.order_safety_commands h WHERE h.order_id=t.order_id ORDER BY h.version DESC LIMIT 1),false))) THEN o.delivery_address
            ELSE NULL::text
        END AS delivery_address,
        CASE
            WHEN ((d.captain_id IS NOT NULL) AND (t.stage = ANY (ARRAY['assigned'::text, 'authorized'::text, 'picked_up'::text])) AND NOT (t.stage='picked_up' AND coalesce((SELECT h.action='hold' FROM commerce.order_safety_commands h WHERE h.order_id=t.order_id ORDER BY h.version DESC LIMIT 1),false))) THEN o.recipient_name
            ELSE NULL::text
        END AS recipient_name,
    o.delivery_source,
        CASE
            WHEN (d.captain_id IS NOT NULL AND (t.stage IN ('assigned','authorized') OR
             (t.stage='picked_up' AND coalesce((SELECT h.action='hold' FROM commerce.order_safety_commands h
              WHERE h.order_id=t.order_id ORDER BY h.version DESC LIMIT 1),false)))) THEN p.store_name
            ELSE NULL::text
        END AS pickup_store_name,
        CASE
            WHEN (d.captain_id IS NOT NULL AND (t.stage IN ('assigned','authorized') OR
             (t.stage='picked_up' AND coalesce((SELECT h.action='hold' FROM commerce.order_safety_commands h
              WHERE h.order_id=t.order_id ORDER BY h.version DESC LIMIT 1),false)))) THEN p.city
            ELSE NULL::text
        END AS pickup_city,
        CASE
            WHEN (d.captain_id IS NOT NULL AND (t.stage IN ('assigned','authorized') OR
             (t.stage='picked_up' AND coalesce((SELECT h.action='hold' FROM commerce.order_safety_commands h
              WHERE h.order_id=t.order_id ORDER BY h.version DESC LIMIT 1),false)))) THEN p.address
            ELSE NULL::text
        END AS pickup_address,
    ((t.stage = 'offered'::text) AND (d.target_captain_id IS NOT NULL)) AS targeted,
        CASE
            WHEN ((d.captain_id IS NOT NULL) AND (t.stage = ANY (ARRAY['assigned'::text, 'authorized'::text, 'picked_up'::text])) AND NOT (t.stage='picked_up' AND coalesce((SELECT h.action='hold' FROM commerce.order_safety_commands h WHERE h.order_id=t.order_id ORDER BY h.version DESC LIMIT 1),false))) THEN o.delivery_latitude
            ELSE NULL::double precision
        END AS delivery_latitude,
        CASE
            WHEN ((d.captain_id IS NOT NULL) AND (t.stage = ANY (ARRAY['assigned'::text, 'authorized'::text, 'picked_up'::text])) AND NOT (t.stage='picked_up' AND coalesce((SELECT h.action='hold' FROM commerce.order_safety_commands h WHERE h.order_id=t.order_id ORDER BY h.version DESC LIMIT 1),false))) THEN o.delivery_longitude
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
        END AS assigned_vehicle,
    (t.stage='picked_up' AND d.captain_id IS NOT NULL AND coalesce(
      (SELECT h.action='hold' FROM commerce.order_safety_commands h
       WHERE h.order_id=t.order_id ORDER BY h.version DESC LIMIT 1),false)) AS custody_return_available,
    s.window_start AS delivery_window_start,
    s.window_end AS delivery_window_end
   FROM ((((fulfillment.captain_tasks t
     JOIN fulfillment.deliveries d ON ((d.order_id = t.order_id)))
     JOIN commerce.orders o ON ((o.id = t.order_id)))
     LEFT JOIN fulfillment.vehicle_assignment_reservations r ON (((r.id = d.reservation_id) AND (r.kind = 'store'::text) AND (r.task_id = t.order_id) AND (r.captain_person_id = d.captain_id))))
     LEFT JOIN fulfillment.pickup_locations p ON ((p.order_id = t.order_id)))
     LEFT JOIN commerce.order_delivery_schedules s ON s.order_id=t.order_id;
