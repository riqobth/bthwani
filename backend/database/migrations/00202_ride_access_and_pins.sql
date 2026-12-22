-- +goose Up
-- Add optional independent pickup/drop-off access details and map pin coordinates
-- to mobility.rides. Unassigned Captain offers keep these private.
ALTER TABLE mobility.rides
    ADD COLUMN pickup_access_note text,
    ADD COLUMN dropoff_access_note text,
    ADD COLUMN pickup_latitude double precision,
    ADD COLUMN pickup_longitude double precision,
    ADD COLUMN dropoff_latitude double precision,
    ADD COLUMN dropoff_longitude double precision;

ALTER TABLE mobility.rides
    ADD CONSTRAINT rides_pickup_access_note_check
        CHECK (pickup_access_note IS NULL OR (char_length(pickup_access_note) BETWEEN 1 AND 160 AND pickup_access_note !~ '[[:cntrl:]]')),
    ADD CONSTRAINT rides_dropoff_access_note_check
        CHECK (dropoff_access_note IS NULL OR (char_length(dropoff_access_note) BETWEEN 1 AND 160 AND dropoff_access_note !~ '[[:cntrl:]]')),
    ADD CONSTRAINT rides_pickup_pin_check
        CHECK (
            (pickup_latitude IS NULL AND pickup_longitude IS NULL)
            OR (
                pickup_latitude IS NOT NULL AND pickup_longitude IS NOT NULL
                AND pickup_latitude = pickup_latitude AND pickup_longitude = pickup_longitude
                AND pickup_latitude BETWEEN -90 AND 90
                AND pickup_longitude BETWEEN -180 AND 180
            )
        ),
    ADD CONSTRAINT rides_dropoff_pin_check
        CHECK (
            (dropoff_latitude IS NULL AND dropoff_longitude IS NULL)
            OR (
                dropoff_latitude IS NOT NULL AND dropoff_longitude IS NOT NULL
                AND dropoff_latitude = dropoff_latitude AND dropoff_longitude = dropoff_longitude
                AND dropoff_latitude BETWEEN -90 AND 90
                AND dropoff_longitude BETWEEN -180 AND 180
            )
        );

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.ride_json(r mobility.rides)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
    SELECT jsonb_build_object(
        'id', r.id,
        'customerPersonId', r.customer_person_id,
        'captainPersonId', r.captain_person_id,
        'pickupAreaId', r.pickup_area_id,
        'pickupAddress', r.pickup_address,
        'pickupAccessNote', r.pickup_access_note,
        'pickupLatitude', r.pickup_latitude,
        'pickupLongitude', r.pickup_longitude,
        'dropoffAreaId', r.dropoff_area_id,
        'dropoffAddress', r.dropoff_address,
        'dropoffAccessNote', r.dropoff_access_note,
        'dropoffLatitude', r.dropoff_latitude,
        'dropoffLongitude', r.dropoff_longitude,
        'vehicleClass', r.vehicle_class,
        'status', r.status,
        'fareMinor', r.fare_minor,
        'fareCurrency', r.fare_currency,
        'revision', r.revision,
        'createdAt', r.created_at,
        'updatedAt', r.updated_at
    );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION mobility.request_ride(
    subject uuid,
    p_area bigint,
    p_addr text,
    d_area bigint,
    d_addr text,
    v_class text,
    req uuid,
    p_access_note text,
    p_lat double precision,
    p_lng double precision,
    d_access_note text,
    d_lat double precision,
    d_lng double precision
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
REVOKE ALL ON FUNCTION mobility.request_ride(uuid,bigint,text,bigint,text,text,uuid,text,double precision,double precision,text,double precision,double precision) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION mobility.request_ride(uuid,bigint,text,bigint,text,text,uuid,text,double precision,double precision,text,double precision,double precision) TO scope_runtime;

-- Keep legacy 7-arg signature delegating cleanly to the 13-arg function.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.request_ride(
    subject uuid,
    p_area bigint,
    p_addr text,
    d_area bigint,
    d_addr text,
    v_class text,
    req uuid
)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT mobility.request_ride(
        subject, p_area, p_addr, d_area, d_addr, v_class, req,
        NULL::text, NULL::double precision, NULL::double precision,
        NULL::text, NULL::double precision, NULL::double precision
    );
$$;
-- +goose StatementEnd

-- +goose Down
-- Preserve ride access details and pin coordinate columns through forward recovery.
