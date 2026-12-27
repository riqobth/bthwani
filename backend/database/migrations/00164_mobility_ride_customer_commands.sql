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
REVOKE ALL ON FUNCTION mobility.approve_customer_ride_fare(subject uuid, target_id bigint, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.approve_customer_ride_fare(subject uuid, target_id bigint, expected_revision bigint) TO scope_runtime;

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
REVOKE ALL ON FUNCTION mobility.cancel_customer_ride(subject uuid, target_id bigint, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.cancel_customer_ride(subject uuid, target_id bigint, expected_revision bigint) TO scope_runtime;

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
REVOKE ALL ON FUNCTION mobility.rate_customer_ride(subject uuid, target_id bigint, score bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.rate_customer_ride(subject uuid, target_id bigint, score bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT mobility.request_ride(subject,p_area,p_addr,d_area,d_addr,v_class,NULL::uuid);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text) TO scope_runtime;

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
REVOKE ALL ON FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text, req uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text, req uuid) TO scope_runtime;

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
REVOKE ALL ON FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text, req uuid, p_access_note text, p_lat double precision, p_lng double precision, d_access_note text, d_lat double precision, d_lng double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text, req uuid, p_access_note text, p_lat double precision, p_lng double precision, d_access_note text, d_lat double precision, d_lng double precision) TO scope_runtime;
