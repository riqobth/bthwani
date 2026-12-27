-- +goose Up
SET LOCAL check_function_bodies = off;
-- +goose StatementBegin
CREATE FUNCTION mobility.approve_customer_ride_fare(subject uuid, target_id bigint, expected_revision bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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

-- +goose StatementBegin
CREATE FUNCTION mobility.cancel_customer_ride(subject uuid, target_id bigint, expected_revision bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    person_id bigint;
    existing mobility.rides;
BEGIN
    SELECT l.person_id INTO person_id FROM identity.identity_links l WHERE l.provider_subject = subject;
    IF person_id IS NULL THEN
        RETURN NULL;
    END IF;
    SELECT * INTO existing FROM mobility.rides WHERE id = target_id AND customer_person_id = person_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'ride revision conflict' USING ERRCODE = '40001';
    END IF;
    IF existing.status NOT IN ('requested', 'assigned') THEN
        RAISE EXCEPTION 'ride cannot be cancelled' USING ERRCODE = '22023';
    END IF;
    IF existing.status = 'assigned' THEN
        PERFORM fulfillment.finish_vehicle_assignment('ride', target_id, existing.reservation_id, 'cancelled');
    END IF;
    UPDATE mobility.rides
    SET status = 'cancelled', revision = revision + 1, updated_at = clock_timestamp()
    WHERE id = target_id
    RETURNING * INTO existing;
    RETURN mobility.ride_json(existing);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION mobility.captain_list_rides(subject uuid) RETURNS jsonb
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
CREATE FUNCTION mobility.captain_transition_ride(subject uuid, target_id bigint, expected_revision bigint, action text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT mobility.captain_transition_ride_with_vehicle(subject, target_id, expected_revision, action, NULL, NULL, NULL);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION mobility.captain_transition_ride_with_vehicle(subject uuid, target_id bigint, expected_revision bigint, action text, p_vehicle_id bigint, p_selection_revision bigint, p_identity_revision bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    available_until timestamptz;
    existing mobility.rides;
    gate_active boolean;
    receipt jsonb;
    res_id bigint;
BEGIN
    SELECT active INTO gate_active FROM fulfillment.vehicle_assignment_activation WHERE id = 1 FOR SHARE;
    SELECT c.person_id, c.available_until INTO cap_id, available_until
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject
    FOR SHARE OF c;
    IF cap_id IS NULL THEN RETURN NULL; END IF;
    SELECT * INTO existing FROM mobility.rides WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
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
        res_id := NULL;
        IF gate_active THEN
            IF p_vehicle_id IS NULL OR p_selection_revision IS NULL OR p_identity_revision IS NULL THEN
                RAISE EXCEPTION 'vehicle binding required after activation' USING ERRCODE = '40001';
            END IF;
            receipt := fulfillment.reserve_vehicle_assignment(
                'ride', target_id, existing.revision + 1, cap_id,
                p_vehicle_id, p_selection_revision, p_identity_revision, existing.vehicle_class
            );
            res_id := (receipt ->> 'reservationId')::bigint;
        END IF;
        UPDATE mobility.rides
        SET status = 'assigned', captain_person_id = cap_id, reservation_id = res_id,
            revision = revision + 1, updated_at = clock_timestamp()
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
        PERFORM fulfillment.finish_vehicle_assignment('ride', target_id, existing.reservation_id, 'completed');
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

-- +goose StatementBegin
CREATE FUNCTION mobility.operator_list_rides() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(mobility.ride_json(r) ORDER BY r.id DESC), '[]'::jsonb)
    FROM mobility.rides r;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION mobility.operator_quote_ride(target_id bigint, expected_revision bigint, amount bigint, currency text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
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
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION mobility.rate_customer_ride(subject uuid, target_id bigint, score bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; r mobility.rides;
BEGIN
 IF score IS NULL OR score NOT BETWEEN 1 AND 5 THEN
  RAISE EXCEPTION 'invalid rating' USING ERRCODE='22023';
 END IF;
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF person IS NULL THEN RETURN NULL; END IF;
 SELECT * INTO r FROM mobility.rides WHERE id=target_id AND customer_person_id=person FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF r.status<>'completed' THEN
  RAISE EXCEPTION 'ride not completed' USING ERRCODE='40001';
 END IF;
 IF r.rating IS NOT NULL THEN
  IF r.rating=score THEN RETURN mobility.ride_json(r); END IF;
  RAISE EXCEPTION 'ride already rated' USING ERRCODE='40001';
 END IF;
 UPDATE mobility.rides SET rating=score,revision=revision+1,updated_at=clock_timestamp()
 WHERE id=target_id RETURNING * INTO r;
 RETURN mobility.ride_json(r);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT mobility.request_ride(subject,p_area,p_addr,d_area,d_addr,v_class,NULL::uuid);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text, req uuid) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT mobility.request_ride(
        subject, p_area, p_addr, d_area, d_addr, v_class, req,
        NULL::text, NULL::double precision, NULL::double precision,
        NULL::text, NULL::double precision, NULL::double precision
    );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text, req uuid, p_access_note text, p_lat double precision, p_lng double precision, d_access_note text, d_lat double precision, d_lng double precision) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    person_id bigint;
    row_out mobility.rides;
    norm_p text := btrim(coalesce(p_addr, ''));
    norm_d text := btrim(coalesce(d_addr, ''));
    norm_p_note text := nullif(btrim(coalesce(p_access_note, '')), '');
    norm_d_note text := nullif(btrim(coalesce(d_access_note, '')), '');
BEGIN
    SELECT l.person_id INTO person_id FROM identity.identity_links l WHERE l.provider_subject = subject;
    IF person_id IS NULL THEN
        RETURN NULL;
    END IF;
    IF req = '00000000-0000-0000-0000-000000000000'::uuid THEN
        RAISE EXCEPTION 'invalid request ID' USING ERRCODE = '22023';
    END IF;
    IF p_area IS NULL OR p_area <= 0 OR d_area IS NULL OR d_area <= 0 THEN
        RAISE EXCEPTION 'invalid service area' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_p) NOT BETWEEN 1 AND 240 OR norm_p ~ '[[:cntrl:]]'
       OR char_length(norm_d) NOT BETWEEN 1 AND 240 OR norm_d ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid ride address' USING ERRCODE = '22023';
    END IF;
    IF v_class IS NULL OR v_class NOT IN ('economy', 'comfort', 'motorcycle') THEN
        RAISE EXCEPTION 'invalid vehicle class' USING ERRCODE = '22023';
    END IF;
    IF (norm_p_note IS NOT NULL AND (char_length(norm_p_note) > 160 OR norm_p_note ~ '[[:cntrl:]]'))
       OR (norm_d_note IS NOT NULL AND (char_length(norm_d_note) > 160 OR norm_d_note ~ '[[:cntrl:]]')) THEN
        RAISE EXCEPTION 'invalid ride access note' USING ERRCODE = '22023';
    END IF;
    IF (p_lat IS NULL) IS DISTINCT FROM (p_lng IS NULL)
       OR (p_lat IS NOT NULL AND (p_lat <> p_lat OR p_lng <> p_lng OR p_lat < -90 OR p_lat > 90 OR p_lng < -180 OR p_lng > 180)) THEN
        RAISE EXCEPTION 'invalid pickup coordinates' USING ERRCODE = '22023';
    END IF;
    IF (d_lat IS NULL) IS DISTINCT FROM (d_lng IS NULL)
       OR (d_lat IS NOT NULL AND (d_lat <> d_lat OR d_lng <> d_lng OR d_lat < -90 OR d_lat > 90 OR d_lng < -180 OR d_lng > 180)) THEN
        RAISE EXCEPTION 'invalid dropoff coordinates' USING ERRCODE = '22023';
    END IF;
    INSERT INTO mobility.rides (
        customer_person_id, pickup_area_id, pickup_address, dropoff_area_id, dropoff_address,
        vehicle_class, request_id,
        pickup_access_note, pickup_latitude, pickup_longitude,
        dropoff_access_note, dropoff_latitude, dropoff_longitude
    ) VALUES (
        person_id, p_area, norm_p, d_area, norm_d,
        v_class, req,
        norm_p_note, p_lat, p_lng,
        norm_d_note, d_lat, d_lng
    ) ON CONFLICT (customer_person_id, request_id) DO NOTHING RETURNING * INTO row_out;
    IF NOT FOUND THEN
        SELECT r.* INTO STRICT row_out
        FROM mobility.rides r
        WHERE r.customer_person_id = person_id AND r.request_id = req;
        IF (row_out.pickup_area_id, row_out.pickup_address, row_out.dropoff_area_id,
            row_out.dropoff_address, row_out.vehicle_class,
            row_out.pickup_access_note, row_out.pickup_latitude, row_out.pickup_longitude,
            row_out.dropoff_access_note, row_out.dropoff_latitude, row_out.dropoff_longitude)
            IS DISTINCT FROM (p_area, norm_p, d_area, norm_d, v_class,
            norm_p_note, p_lat, p_lng, norm_d_note, d_lat, d_lng) THEN
            RAISE EXCEPTION 'ride request ID already used for a different intent' USING ERRCODE = '23505';
        END IF;
    ELSE
        PERFORM geography.require_active_service_areas(p_area, d_area);
    END IF;
    RETURN mobility.ride_json(row_out);
END;
$$;
-- +goose StatementEnd

CREATE TABLE mobility.rides (
    id bigint NOT NULL,
    customer_person_id bigint NOT NULL,
    captain_person_id bigint,
    pickup_area_id bigint NOT NULL,
    pickup_address text NOT NULL,
    dropoff_area_id bigint NOT NULL,
    dropoff_address text NOT NULL,
    vehicle_class text NOT NULL,
    status text DEFAULT 'requested'::text NOT NULL,
    fare_minor bigint,
    fare_currency text,
    revision bigint DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    request_id uuid,
    pickup_access_note text,
    dropoff_access_note text,
    pickup_latitude double precision,
    pickup_longitude double precision,
    dropoff_latitude double precision,
    dropoff_longitude double precision,
    fare_approved_revision bigint,
    rating smallint,
    reservation_id bigint,
    CONSTRAINT ride_fare_approval_check CHECK (((fare_approved_revision IS NULL) OR ((fare_minor IS NOT NULL) AND (fare_approved_revision > 0) AND (fare_approved_revision <= revision)))),
    CONSTRAINT ride_rating_check CHECK (((rating IS NULL) OR ((status = 'completed'::text) AND ((rating >= 1) AND (rating <= 5))))),
    CONSTRAINT rides_check CHECK (((fare_minor IS NULL) = (fare_currency IS NULL))),
    CONSTRAINT rides_check1 CHECK ((((status = 'requested'::text) AND (captain_person_id IS NULL)) OR ((status = ANY (ARRAY['assigned'::text, 'arrived'::text, 'in_progress'::text, 'completed'::text])) AND (captain_person_id IS NOT NULL)) OR (status = 'cancelled'::text))),
    CONSTRAINT rides_dropoff_access_note_check CHECK (((dropoff_access_note IS NULL) OR ((char_length(dropoff_access_note) >= 1) AND (char_length(dropoff_access_note) <= 160) AND (dropoff_access_note !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT rides_dropoff_address_check CHECK (((dropoff_address = btrim(dropoff_address)) AND ((char_length(dropoff_address) >= 1) AND (char_length(dropoff_address) <= 240)) AND (dropoff_address !~ '[[:cntrl:]]'::text))),
    CONSTRAINT rides_dropoff_pin_check CHECK ((((dropoff_latitude IS NULL) AND (dropoff_longitude IS NULL)) OR ((dropoff_latitude IS NOT NULL) AND (dropoff_longitude IS NOT NULL) AND (dropoff_latitude = dropoff_latitude) AND (dropoff_longitude = dropoff_longitude) AND ((dropoff_latitude >= ('-90'::integer)::double precision) AND (dropoff_latitude <= (90)::double precision)) AND ((dropoff_longitude >= ('-180'::integer)::double precision) AND (dropoff_longitude <= (180)::double precision))))),
    CONSTRAINT rides_fare_currency_check CHECK (((fare_currency IS NULL) OR (fare_currency ~ '^[A-Z]{3}$'::text))),
    CONSTRAINT rides_fare_minor_check CHECK (((fare_minor IS NULL) OR (fare_minor >= 0))),
    CONSTRAINT rides_pickup_access_note_check CHECK (((pickup_access_note IS NULL) OR ((char_length(pickup_access_note) >= 1) AND (char_length(pickup_access_note) <= 160) AND (pickup_access_note !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT rides_pickup_address_check CHECK (((pickup_address = btrim(pickup_address)) AND ((char_length(pickup_address) >= 1) AND (char_length(pickup_address) <= 240)) AND (pickup_address !~ '[[:cntrl:]]'::text))),
    CONSTRAINT rides_pickup_pin_check CHECK ((((pickup_latitude IS NULL) AND (pickup_longitude IS NULL)) OR ((pickup_latitude IS NOT NULL) AND (pickup_longitude IS NOT NULL) AND (pickup_latitude = pickup_latitude) AND (pickup_longitude = pickup_longitude) AND ((pickup_latitude >= ('-90'::integer)::double precision) AND (pickup_latitude <= (90)::double precision)) AND ((pickup_longitude >= ('-180'::integer)::double precision) AND (pickup_longitude <= (180)::double precision))))),
    CONSTRAINT rides_revision_check CHECK ((revision >= 1)),
    CONSTRAINT rides_status_check CHECK ((status = ANY (ARRAY['requested'::text, 'assigned'::text, 'arrived'::text, 'in_progress'::text, 'completed'::text, 'cancelled'::text]))),
    CONSTRAINT rides_vehicle_class_check CHECK ((vehicle_class = ANY (ARRAY['economy'::text, 'comfort'::text, 'motorcycle'::text])))
);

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
