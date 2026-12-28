-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION mobility.customer_ride_history(subject uuid, before_id bigint, exact_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; active jsonb; items jsonb; more boolean;
BEGIN
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject;
 IF person IS NULL THEN RETURN NULL; END IF;
 SELECT coalesce(jsonb_agg(mobility.ride_json(r) ORDER BY r.id DESC),'[]'::jsonb)
 INTO active FROM mobility.rides r WHERE r.customer_person_id=person AND r.status NOT IN ('completed','cancelled');
 SELECT coalesce(jsonb_agg(mobility.ride_json(item) ORDER BY id DESC) FILTER (WHERE n<=20),'[]'::jsonb),
  count(*)>20 INTO items,more FROM (
   SELECT r AS item,r.id,row_number() OVER (ORDER BY r.id DESC) n
   FROM mobility.rides r WHERE r.customer_person_id=person
    AND r.status IN ('completed','cancelled') AND (before_id IS NULL OR r.id<before_id)
    AND (exact_id IS NULL OR r.id=exact_id) ORDER BY r.id DESC LIMIT 21
  ) page;
 RETURN jsonb_build_object('active',active,'items',items,'more',more);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.customer_ride_history(subject uuid, before_id bigint, exact_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.customer_ride_history(subject uuid, before_id bigint, exact_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION mobility.get_ride_submission(subject uuid, req uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT mobility.ride_json(r) FROM identity.identity_links l
    JOIN mobility.rides r ON r.customer_person_id=l.person_id
    WHERE l.provider_subject=subject AND r.request_id=req;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.get_ride_submission(subject uuid, req uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.get_ride_submission(subject uuid, req uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION mobility.list_customer_rides(subject uuid) RETURNS jsonb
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
        SELECT jsonb_agg(mobility.ride_json(r) ORDER BY r.id DESC)
        FROM mobility.rides r
        WHERE r.customer_person_id = person_id
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.list_customer_rides(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.list_customer_rides(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION mobility.ride_json(r mobility.rides) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION mobility.ride_json(r mobility.rides) FROM PUBLIC;
