-- +goose Up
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
            WHERE x.order_id=o.id) AS returned_items, o.delivery_latitude, o.delivery_longitude,
           (SELECT jsonb_build_object(
        'vehicleType', h.snapshot ->> 'vehicle_type', 'plateNumber', h.snapshot ->> 'plate_number',
        'makeModel', h.snapshot ->> 'make_model', 'color', h.snapshot ->> 'color')
      FROM fulfillment.vehicle_assignment_reservations vr
      JOIN LATERAL (
        SELECT vh.snapshot FROM fulfillment.vehicle_registry_history vh
        WHERE vh.vehicle_id = vr.vehicle_id
          AND (vh.snapshot ->> 'identity_revision')::bigint = vr.identity_revision
          AND vh.recorded_at <= vr.created_at
        ORDER BY vh.revision DESC LIMIT 1
      ) h ON true
      WHERE vr.id = (SELECT d2.reservation_id FROM fulfillment.deliveries d2 WHERE d2.order_id = o.id) AND vr.kind = 'store' AND vr.task_id = o.id) AS assigned_vehicle
    FROM commerce.orders o
    JOIN identity.identity_links l ON l.person_id = o.customer_person_id
    LEFT JOIN fulfillment.delivery_progress d ON d.order_id = o.id
    LEFT JOIN commerce.order_pickup_locations pl ON pl.order_id=o.id
    LEFT JOIN commerce.after_delivery_reviews r ON r.order_id=o.id;
CREATE OR REPLACE VIEW commerce.store_orders AS
    SELECT l.provider_subject, o.id, o.store_id, o.status, o.currency, o.total_minor, o.revision,
           coalesce(d.stage, CASE WHEN raw.stage = 'withdrawn' THEN 'withdrawn' END, '')::text AS delivery_status,
           o.handover_method, o.delivery_service_area_id, o.delivery_city_name,
           o.delivery_service_area_name, o.delivery_address, o.recipient_name,
           o.delivery_source, pl.location AS pickup_location,
           CASE WHEN r.order_id IS NOT NULL THEN jsonb_build_object(
               'orderId',r.order_id,'reason',r.reason,'submittedAt',r.submitted_at,'acknowledgedAt',r.acknowledged_at) END AS after_delivery_review,
           (SELECT jsonb_agg(x.detail ORDER BY x.item_id) FROM commerce.return_inspection_projection x
            WHERE x.order_id=o.id) AS returned_items,
           (SELECT jsonb_build_object(
        'vehicleType', h.snapshot ->> 'vehicle_type', 'plateNumber', h.snapshot ->> 'plate_number',
        'makeModel', h.snapshot ->> 'make_model', 'color', h.snapshot ->> 'color')
      FROM fulfillment.vehicle_assignment_reservations vr
      JOIN LATERAL (
        SELECT vh.snapshot FROM fulfillment.vehicle_registry_history vh
        WHERE vh.vehicle_id = vr.vehicle_id
          AND (vh.snapshot ->> 'identity_revision')::bigint = vr.identity_revision
          AND vh.recorded_at <= vr.created_at
        ORDER BY vh.revision DESC LIMIT 1
      ) h ON true
      WHERE vr.id = raw.reservation_id AND vr.kind = 'store' AND vr.task_id = o.id) AS assigned_vehicle
    FROM commerce.orders o
    JOIN merchants.store_owners so ON so.store_id = o.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = o.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    LEFT JOIN fulfillment.delivery_progress d ON d.order_id = o.id
    LEFT JOIN fulfillment.deliveries raw ON raw.order_id = o.id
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
           THEN o.delivery_longitude END AS delivery_longitude,
      CASE WHEN t.stage = 'offered' AND d.target_captain_id IS NOT NULL
                AND d.target_vehicle_id IS NOT NULL
           THEN jsonb_build_object('vehicleId',d.target_vehicle_id,
                'selectionRevision',d.target_selection_revision,'identityRevision',d.target_identity_revision)
           WHEN t.stage IN ('assigned','authorized','picked_up') AND r.id IS NOT NULL
           THEN jsonb_build_object('vehicleId',r.vehicle_id,
                'selectionRevision',r.selection_revision,'identityRevision',r.identity_revision)
      END AS vehicle_binding,
      CASE WHEN t.stage IN ('assigned','authorized','picked_up') THEN (SELECT jsonb_build_object(
        'vehicleType', h.snapshot ->> 'vehicle_type', 'plateNumber', h.snapshot ->> 'plate_number',
        'makeModel', h.snapshot ->> 'make_model', 'color', h.snapshot ->> 'color')
      FROM fulfillment.vehicle_assignment_reservations vr
      JOIN LATERAL (
        SELECT vh.snapshot FROM fulfillment.vehicle_registry_history vh
        WHERE vh.vehicle_id = vr.vehicle_id
          AND (vh.snapshot ->> 'identity_revision')::bigint = vr.identity_revision
          AND vh.recorded_at <= vr.created_at
        ORDER BY vh.revision DESC LIMIT 1
      ) h ON true
      WHERE vr.id = d.reservation_id AND vr.kind = 'store' AND vr.task_id = t.order_id) END AS assigned_vehicle
    FROM fulfillment.captain_tasks t
    JOIN fulfillment.deliveries d ON d.order_id=t.order_id
    JOIN commerce.orders o ON o.id=t.order_id
    LEFT JOIN fulfillment.vehicle_assignment_reservations r
      ON r.id = d.reservation_id AND r.kind = 'store' AND r.task_id = t.order_id
         AND r.captain_person_id = d.captain_id
    LEFT JOIN fulfillment.pickup_locations p ON p.order_id=t.order_id;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.ride_json(r mobility.rides)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
    SELECT jsonb_build_object(
        'id', r.id, 'customerPersonId', r.customer_person_id,
        'captainPersonId', r.captain_person_id, 'pickupAreaId', r.pickup_area_id,
        'pickupAddress', r.pickup_address, 'pickupAccessNote', r.pickup_access_note,
        'pickupLatitude', r.pickup_latitude, 'pickupLongitude', r.pickup_longitude,
        'dropoffAreaId', r.dropoff_area_id, 'dropoffAddress', r.dropoff_address,
        'dropoffAccessNote', r.dropoff_access_note, 'dropoffLatitude', r.dropoff_latitude,
        'dropoffLongitude', r.dropoff_longitude, 'vehicleClass', r.vehicle_class, 'status', r.status,
        'fareMinor', r.fare_minor, 'fareCurrency', r.fare_currency,
        'fareApproved', r.fare_approved_revision IS NOT NULL, 'rating', r.rating,
        'revision', r.revision, 'createdAt', r.created_at, 'updatedAt', r.updated_at
    ) || CASE WHEN r.reservation_id IS NULL THEN '{}'::jsonb ELSE jsonb_strip_nulls(jsonb_build_object('assignedVehicle', (SELECT jsonb_build_object(
        'vehicleType', h.snapshot ->> 'vehicle_type', 'plateNumber', h.snapshot ->> 'plate_number',
        'makeModel', h.snapshot ->> 'make_model', 'color', h.snapshot ->> 'color')
      FROM fulfillment.vehicle_assignment_reservations vr
      JOIN LATERAL (
        SELECT vh.snapshot FROM fulfillment.vehicle_registry_history vh
        WHERE vh.vehicle_id = vr.vehicle_id
          AND (vh.snapshot ->> 'identity_revision')::bigint = vr.identity_revision
          AND vh.recorded_at <= vr.created_at
        ORDER BY vh.revision DESC LIMIT 1
      ) h ON true
      WHERE vr.id = r.reservation_id AND vr.kind = 'ride' AND vr.task_id = r.id))) END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.parcel_json(p logistics.parcel_requests) RETURNS jsonb
LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
    SELECT jsonb_build_object(
        'id', p.id, 'customerPersonId', p.customer_person_id, 'captainPersonId', p.captain_person_id,
        'pickupAreaId', p.pickup_area_id, 'pickupAddress', p.pickup_address,
        'pickupAccessNote', p.pickup_access_note, 'pickupLatitude', p.pickup_latitude, 'pickupLongitude', p.pickup_longitude,
        'dropoffAreaId', p.dropoff_area_id, 'dropoffAddress', p.dropoff_address,
        'dropoffAccessNote', p.dropoff_access_note, 'dropoffLatitude', p.dropoff_latitude, 'dropoffLongitude', p.dropoff_longitude,
        'recipientName', p.recipient_name, 'parcelDescription', p.parcel_description,
        'itemType', p.item_type, 'sizeClass', p.size_class, 'weightGrams', p.weight_grams, 'fragile', p.fragile,
        'status', p.status, 'quoteMinor', p.quote_minor, 'quoteCurrency', p.quote_currency, 'quoteExpiresAt', p.quote_expires_at,
        'operatorNote', p.operator_note, 'quoteApproved', p.quote_approved_revision IS NOT NULL,
        'exceptionReason', p.exception_reason, 'exceptionNote', p.exception_note, 'exceptionCount', p.exception_count,
        'exceptionAt', p.exception_at, 'revision', p.revision, 'createdAt', p.created_at, 'updatedAt', p.updated_at,
        'parcelPolicyVersion', p.parcel_policy_version,
        'parcelPolicyReturnReasons', (SELECT to_jsonb(v.return_reasons)
            FROM logistics.parcel_policy_versions v WHERE v.version = p.parcel_policy_version)
    ) || CASE WHEN p.reservation_id IS NULL THEN '{}'::jsonb ELSE jsonb_strip_nulls(jsonb_build_object('assignedVehicle', (SELECT jsonb_build_object(
        'vehicleType', h.snapshot ->> 'vehicle_type', 'plateNumber', h.snapshot ->> 'plate_number',
        'makeModel', h.snapshot ->> 'make_model', 'color', h.snapshot ->> 'color')
      FROM fulfillment.vehicle_assignment_reservations vr
      JOIN LATERAL (
        SELECT vh.snapshot FROM fulfillment.vehicle_registry_history vh
        WHERE vh.vehicle_id = vr.vehicle_id
          AND (vh.snapshot ->> 'identity_revision')::bigint = vr.identity_revision
          AND vh.recorded_at <= vr.created_at
        ORDER BY vh.revision DESC LIMIT 1
      ) h ON true
      WHERE vr.id = p.reservation_id AND vr.kind = 'parcel' AND vr.task_id = p.id))) END;
$$;
-- +goose StatementEnd
-- +goose Down
-- Forward recovery preserves captured vehicle snapshots.
