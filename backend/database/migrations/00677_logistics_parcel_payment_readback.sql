-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.parcel_json(p logistics.parcel_requests) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', p.id, 'customerPersonId', p.customer_person_id, 'captainPersonId', p.captain_person_id,
        'pickupAreaId', p.pickup_area_id, 'pickupAddress', p.pickup_address,
        'pickupAccessNote', p.pickup_access_note, 'pickupLatitude', p.pickup_latitude, 'pickupLongitude', p.pickup_longitude,
        'dropoffAreaId', p.dropoff_area_id, 'dropoffAddress', p.dropoff_address,
        'dropoffAccessNote', p.dropoff_access_note, 'dropoffLatitude', p.dropoff_latitude, 'dropoffLongitude', p.dropoff_longitude,
        'recipientName', p.recipient_name, 'parcelDescription', p.parcel_description,
        'itemType', p.item_type, 'sizeClass', p.size_class, 'weightGrams', p.weight_grams, 'fragile', p.fragile,
        'status', p.status, 'quoteMinor', p.quote_minor, 'quoteCurrency', p.quote_currency, 'quoteExpiresAt', p.quote_expires_at,
        'operatorNote', p.operator_note, 'quoteApproved', p.quote_approved_revision IS NOT NULL AND EXISTS (SELECT FROM finance.parcel_payments x WHERE x.parcel_id=p.id),
        'exceptionReason', p.exception_reason, 'exceptionNote', p.exception_note, 'exceptionCount', p.exception_count,
        'exceptionAt', p.exception_at, 'revision', p.revision, 'createdAt', p.created_at, 'updatedAt', p.updated_at,
        'parcelPolicyVersion', p.parcel_policy_version,
        'parcelPolicyReturnReasons', (SELECT to_jsonb(v.return_reasons)
            FROM logistics.parcel_policy_versions v WHERE v.version = p.parcel_policy_version)
    ) || finance.parcel_payment_view(p.id,false) || CASE WHEN p.reservation_id IS NULL THEN '{}'::jsonb ELSE jsonb_strip_nulls(jsonb_build_object('assignedVehicle', (SELECT jsonb_build_object(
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
REVOKE ALL ON FUNCTION logistics.parcel_json(p logistics.parcel_requests) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.captain_list_parcels(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    available_until timestamptz;
    has_hold boolean;
BEGIN
    SELECT c.person_id, c.available_until INTO cap_id, available_until
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject;
    IF cap_id IS NULL THEN
        RETURN NULL;
    END IF;
    SELECT EXISTS(
      SELECT 1 FROM fulfillment.vehicle_registry_selections sel
      JOIN fulfillment.registered_vehicle_holds h ON h.vehicle_id = sel.vehicle_id AND h.released_at IS NULL
      WHERE sel.captain_person_id = cap_id
    ) INTO has_hold;
    RETURN coalesce((
        SELECT jsonb_agg(CASE WHEN p.captain_person_id = cap_id THEN
          CASE WHEN p.status = 'in_transit' THEN logistics.parcel_json(p) || jsonb_build_object('handoffCode', p.handoff_code)
               ELSE logistics.parcel_json(p) END || finance.parcel_payment_view(p.id,true)
          ELSE jsonb_build_object(
            'id', p.id, 'status', p.status, 'revision', p.revision,
            'pickupAreaId', p.pickup_area_id, 'dropoffAreaId', p.dropoff_area_id,
            'pickupAreaName', (SELECT a.name || ' — ' || c.name FROM geography.service_areas a JOIN geography.cities c ON c.id = a.city_id WHERE a.id = p.pickup_area_id),
            'dropoffAreaName', (SELECT a.name || ' — ' || c.name FROM geography.service_areas a JOIN geography.cities c ON c.id = a.city_id WHERE a.id = p.dropoff_area_id),
            'itemType', p.item_type, 'sizeClass', p.size_class, 'weightGrams', p.weight_grams, 'fragile', p.fragile,
            'quoteMinor', p.quote_minor, 'quoteCurrency', p.quote_currency, 'quoteExpiresAt', p.quote_expires_at,
            'createdAt', p.created_at, 'updatedAt', p.updated_at
          ) || finance.parcel_payment_view(p.id,true) END ORDER BY p.id DESC)
        FROM logistics.parcel_requests p
        WHERE (p.status = 'quoted' AND p.quote_minor IS NOT NULL AND p.captain_person_id IS NULL AND p.quote_approved_revision = p.revision AND EXISTS (SELECT FROM finance.parcel_payments x WHERE x.parcel_id=p.id)
               AND (p.quote_expires_at IS NULL OR p.quote_expires_at > statement_timestamp())
               AND NOT has_hold AND available_until > statement_timestamp()
               AND NOT EXISTS (
                   SELECT 1 FROM unnest(ARRAY[p.pickup_area_id, p.dropoff_area_id]) requested(id)
                   LEFT JOIN geography.service_areas a ON a.id = requested.id
                   LEFT JOIN geography.cities c ON c.id = a.city_id
                   WHERE a.active IS DISTINCT FROM true OR c.active IS DISTINCT FROM true
               ))
           OR p.captain_person_id = cap_id
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.captain_list_parcels(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.captain_list_parcels(subject uuid) TO scope_runtime;
