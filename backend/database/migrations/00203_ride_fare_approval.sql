-- +goose Up
ALTER TABLE mobility.rides ADD COLUMN fare_approved_revision bigint,
 ADD CONSTRAINT ride_fare_approval_check CHECK (fare_approved_revision IS NULL OR
 (fare_minor IS NOT NULL AND fare_approved_revision > 0 AND fare_approved_revision <= revision));

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.ride_json(r mobility.rides)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',r.id,'customerPersonId',r.customer_person_id,
 'captainPersonId',r.captain_person_id,'pickupAreaId',r.pickup_area_id,
 'pickupAddress',r.pickup_address,'pickupAccessNote',r.pickup_access_note,
 'pickupLatitude',r.pickup_latitude,'pickupLongitude',r.pickup_longitude,
 'dropoffAreaId',r.dropoff_area_id,'dropoffAddress',r.dropoff_address,
 'dropoffAccessNote',r.dropoff_access_note,'dropoffLatitude',r.dropoff_latitude,
 'dropoffLongitude',r.dropoff_longitude,'vehicleClass',r.vehicle_class,'status',r.status,
 'fareMinor',r.fare_minor,'fareCurrency',r.fare_currency,
 'fareApproved',r.fare_approved_revision IS NOT NULL,'revision',r.revision,
 'createdAt',r.created_at,'updatedAt',r.updated_at);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION mobility.operator_quote_ride(target_id bigint, expected_revision bigint, amount bigint, currency text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE r mobility.rides; curr text := upper(btrim(currency));
BEGIN
 IF amount IS NULL OR amount < 0 OR amount > 9007199254740991 OR curr IS NULL OR curr !~ '^[A-Z]{3}$' THEN
  RAISE EXCEPTION 'invalid fare' USING ERRCODE='22023';
 END IF;
 SELECT * INTO r FROM mobility.rides WHERE id=target_id FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF expected_revision IS NULL OR r.revision<>expected_revision OR r.status<>'requested' THEN
  RAISE EXCEPTION 'ride changed' USING ERRCODE='40001';
 END IF;
 BEGIN
  PERFORM geography.require_active_service_areas(r.pickup_area_id,r.dropoff_area_id);
 EXCEPTION WHEN invalid_parameter_value THEN
  RAISE EXCEPTION 'ride service area unavailable' USING ERRCODE='40001';
 END;
 UPDATE mobility.rides SET fare_minor=amount,fare_currency=curr,fare_approved_revision=NULL,
 revision=revision+1,updated_at=clock_timestamp() WHERE id=target_id RETURNING * INTO r;
 RETURN mobility.ride_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.operator_quote_ride(bigint,bigint,bigint,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION mobility.operator_quote_ride(bigint,bigint,bigint,text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION mobility.approve_customer_ride_fare(subject uuid,target_id bigint,expected_revision bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE person bigint; r mobility.rides;
BEGIN
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF person IS NULL THEN RETURN NULL; END IF;
 SELECT * INTO r FROM mobility.rides WHERE id=target_id AND customer_person_id=person FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF expected_revision IS NULL OR expected_revision<1 OR expected_revision=9223372036854775807 THEN
  RAISE EXCEPTION 'invalid revision' USING ERRCODE='22023';
 END IF;
 IF r.fare_approved_revision=expected_revision+1 THEN RETURN mobility.ride_json(r); END IF;
 IF r.revision<>expected_revision OR r.status<>'requested' OR r.fare_minor IS NULL THEN
  RAISE EXCEPTION 'ride fare changed' USING ERRCODE='40001';
 END IF;
 BEGIN
  PERFORM geography.require_active_service_areas(r.pickup_area_id,r.dropoff_area_id);
 EXCEPTION WHEN invalid_parameter_value THEN
  RAISE EXCEPTION 'ride service area unavailable' USING ERRCODE='40001';
 END;
 UPDATE mobility.rides SET fare_approved_revision=revision+1,revision=revision+1,
 updated_at=clock_timestamp() WHERE id=target_id RETURNING * INTO r;
 RETURN mobility.ride_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.approve_customer_ride_fare(uuid,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION mobility.approve_customer_ride_fare(uuid,bigint,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.captain_list_rides(subject uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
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
    SELECT EXISTS (
        SELECT 1 FROM fulfillment.vehicle_safety_holds h
        WHERE h.captain_person_id = cap_id AND h.released_at IS NULL
    ) INTO has_hold;
    RETURN coalesce((
        SELECT jsonb_agg(CASE WHEN r.captain_person_id = cap_id THEN mobility.ride_json(r)
          ELSE jsonb_build_object('id',r.id,'status',r.status,'revision',r.revision,
            'pickupAreaId',r.pickup_area_id,'dropoffAreaId',r.dropoff_area_id,
            'pickupAreaName',(SELECT a.name || ' — ' || c.name FROM geography.service_areas a JOIN geography.cities c ON c.id=a.city_id WHERE a.id=r.pickup_area_id),'dropoffAreaName',(SELECT a.name || ' — ' || c.name FROM geography.service_areas a JOIN geography.cities c ON c.id=a.city_id WHERE a.id=r.dropoff_area_id),
            'vehicleClass',r.vehicle_class,'fareMinor',r.fare_minor,'fareCurrency',r.fare_currency,'createdAt',r.created_at,'updatedAt',r.updated_at) END ORDER BY r.id DESC)
        FROM mobility.rides r
        WHERE (r.status = 'requested' AND r.fare_approved_revision = r.revision AND NOT has_hold AND available_until > statement_timestamp()
               AND NOT EXISTS (
                   SELECT 1 FROM unnest(ARRAY[r.pickup_area_id, r.dropoff_area_id]) requested(id)
                   LEFT JOIN geography.service_areas a ON a.id = requested.id
                   LEFT JOIN geography.cities c ON c.id = a.city_id
                   WHERE a.active IS DISTINCT FROM true OR c.active IS DISTINCT FROM true
               ))
           OR r.captain_person_id = cap_id
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.captain_transition_ride(subject uuid, target_id bigint, expected_revision bigint, action text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    cap_id bigint;
    available_until timestamptz;
    existing mobility.rides;
BEGIN
    SELECT c.person_id, c.available_until INTO cap_id, available_until
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject
    FOR SHARE OF c;
    IF cap_id IS NULL THEN
        RETURN NULL;
    END IF;
    SELECT * INTO existing FROM mobility.rides WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF action = 'accept' THEN
        IF available_until IS NULL OR available_until <= clock_timestamp() THEN
            RAISE EXCEPTION 'captain is unavailable for new offers' USING ERRCODE = '40001';
        END IF;
        PERFORM 1 FROM fulfillment.captain_vehicles v
        WHERE v.captain_person_id = cap_id FOR SHARE;
        IF EXISTS (
            SELECT 1 FROM fulfillment.vehicle_safety_holds h
            WHERE h.captain_person_id = cap_id AND h.released_at IS NULL
        ) THEN
            RAISE EXCEPTION 'captain vehicle is under safety hold' USING ERRCODE = '40001';
        END IF;
    END IF;
    IF existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'ride revision conflict' USING ERRCODE = '40001';
    END IF;
    IF action = 'accept' AND existing.status = 'requested' THEN
        IF existing.fare_approved_revision IS DISTINCT FROM existing.revision THEN
            RAISE EXCEPTION 'ride fare not approved' USING ERRCODE = '40001';
        END IF;
        BEGIN
            PERFORM geography.require_active_service_areas(existing.pickup_area_id, existing.dropoff_area_id);
        EXCEPTION WHEN invalid_parameter_value THEN
            RAISE EXCEPTION 'ride service area unavailable' USING ERRCODE = '40001';
        END;
        UPDATE mobility.rides
        SET status = 'assigned', captain_person_id = cap_id, revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSIF action = 'arrive' AND existing.status = 'assigned' AND existing.captain_person_id = cap_id THEN
        UPDATE mobility.rides
        SET status = 'arrived', revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSIF action = 'start' AND existing.status = 'arrived' AND existing.captain_person_id = cap_id THEN
        UPDATE mobility.rides
        SET status = 'in_progress', revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSIF action = 'complete' AND existing.status = 'in_progress' AND existing.captain_person_id = cap_id THEN
        UPDATE mobility.rides
        SET status = 'completed', revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSE
        RAISE EXCEPTION 'invalid ride transition' USING ERRCODE = '22023';
    END IF;
    RETURN mobility.ride_json(existing);
END;
$$;
-- +goose StatementEnd
-- +goose Down
-- Preserve fare consent and ride history through forward recovery.
