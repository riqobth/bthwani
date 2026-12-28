-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION logistics.customer_parcel_history(subject uuid, before_id bigint, exact_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; active jsonb; items jsonb; more boolean;
BEGIN
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject;
 IF person IS NULL THEN RETURN NULL; END IF;
 SELECT coalesce(jsonb_agg(logistics.parcel_json(r) ORDER BY r.id DESC),'[]'::jsonb)
 INTO active FROM logistics.parcel_requests r
 WHERE r.customer_person_id=person AND r.status NOT IN ('delivered','returned','cancelled');
 SELECT coalesce(jsonb_agg(logistics.parcel_json(item) ORDER BY id DESC) FILTER (WHERE n<=20),'[]'::jsonb),
  count(*)>20 INTO items,more FROM (
   SELECT r AS item,r.id,row_number() OVER (ORDER BY r.id DESC) n
   FROM logistics.parcel_requests r WHERE r.customer_person_id=person
    AND r.status IN ('delivered','returned','cancelled') AND (before_id IS NULL OR r.id<before_id)
    AND (exact_id IS NULL OR r.id=exact_id) ORDER BY r.id DESC LIMIT 21
  ) page;
 RETURN jsonb_build_object('active',active,'items',items,'more',more);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.customer_parcel_history(subject uuid, before_id bigint, exact_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.customer_parcel_history(subject uuid, before_id bigint, exact_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.get_parcel_submission(subject uuid, req uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT logistics.parcel_json(p)
    FROM identity.identity_links l
    JOIN logistics.parcel_requests p ON p.customer_person_id = l.person_id
    WHERE l.provider_subject = subject AND p.request_id = req;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.get_parcel_submission(subject uuid, req uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.get_parcel_submission(subject uuid, req uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.list_customer_parcels(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    person_id bigint;
BEGIN
    SELECT l.person_id INTO person_id FROM identity.identity_links l WHERE l.provider_subject = subject;
    IF person_id IS NULL THEN
        RETURN NULL;
    END IF;
    RETURN coalesce((
        SELECT jsonb_agg(logistics.parcel_json(p) ORDER BY p.id DESC)
        FROM logistics.parcel_requests p
        WHERE p.customer_person_id = person_id
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.list_customer_parcels(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.list_customer_parcels(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.parcel_json(p logistics.parcel_requests) RETURNS jsonb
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
REVOKE ALL ON FUNCTION logistics.parcel_json(p logistics.parcel_requests) FROM PUBLIC;
