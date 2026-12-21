-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION geography.require_active_service_areas(pickup bigint, dropoff bigint)
RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE found_count integer;
BEGIN
    IF pickup IS NULL OR dropoff IS NULL OR pickup <= 0 OR dropoff <= 0 THEN
        RAISE EXCEPTION 'invalid service area' USING ERRCODE = '22023';
    END IF;
    -- Lock parent cities before their areas, in stable order.
    PERFORM c.id FROM geography.cities c
    WHERE c.id IN (SELECT a.city_id FROM geography.service_areas a WHERE a.id IN (pickup,dropoff))
    ORDER BY c.id FOR SHARE;
    PERFORM a.id FROM geography.service_areas a
    WHERE a.id IN (pickup,dropoff) ORDER BY a.id FOR SHARE;
    SELECT count(*) INTO found_count FROM geography.service_areas a
    JOIN geography.cities c ON c.id=a.city_id
    WHERE a.id IN (pickup,dropoff) AND a.active AND c.active;
    IF found_count <> (CASE WHEN pickup=dropoff THEN 1 ELSE 2 END) THEN
        RAISE EXCEPTION 'service area unavailable' USING ERRCODE = '22023';
    END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.require_active_service_areas(bigint,bigint) FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.request_ride(
    subject uuid,
    p_area bigint,
    p_addr text,
    d_area bigint,
    d_addr text,
    v_class text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    person_id bigint;
    norm_p text := btrim(coalesce(p_addr, ''));
    norm_d text := btrim(coalesce(d_addr, ''));
    row_out mobility.rides;
BEGIN
    SELECT l.person_id INTO person_id FROM identity.identity_links l WHERE l.provider_subject = subject;
    IF person_id IS NULL THEN
        RETURN NULL;
    END IF;
    IF p_area IS NULL OR p_area <= 0 OR d_area IS NULL OR d_area <= 0 THEN
        RAISE EXCEPTION 'invalid service area' USING ERRCODE = '22023';
    END IF;
    IF v_class IS NULL OR v_class NOT IN ('economy', 'comfort', 'motorcycle') THEN
        RAISE EXCEPTION 'invalid vehicle class' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_p) NOT BETWEEN 1 AND 240 OR norm_p ~ '[[:cntrl:]]'
       OR char_length(norm_d) NOT BETWEEN 1 AND 240 OR norm_d ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid ride address' USING ERRCODE = '22023';
    END IF;
    PERFORM geography.require_active_service_areas(p_area,d_area);
    INSERT INTO mobility.rides (customer_person_id, pickup_area_id, pickup_address, dropoff_area_id, dropoff_address, vehicle_class)
    VALUES (person_id, p_area, norm_p, d_area, norm_d, v_class)
    RETURNING * INTO row_out;
    RETURN mobility.ride_json(row_out);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.create_parcel_request(
    subject uuid,
    p_area bigint,
    p_addr text,
    d_area bigint,
    d_addr text,
    recip text,
    descr text,
    req uuid
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    person_id bigint;
    row_out logistics.parcel_requests;
    norm_p text := btrim(coalesce(p_addr, ''));
    norm_d text := btrim(coalesce(d_addr, ''));
    norm_r text := btrim(coalesce(recip, ''));
    norm_desc text := btrim(coalesce(descr, ''));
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
       OR char_length(norm_d) NOT BETWEEN 1 AND 240 OR norm_d ~ '[[:cntrl:]]'
       OR char_length(norm_r) NOT BETWEEN 1 AND 100 OR norm_r ~ '[[:cntrl:]]'
       OR char_length(norm_desc) NOT BETWEEN 1 AND 200 OR norm_desc ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid parcel fields' USING ERRCODE = '22023';
    END IF;
    INSERT INTO logistics.parcel_requests (
        customer_person_id, pickup_area_id, pickup_address, dropoff_area_id, dropoff_address, recipient_name, parcel_description, request_id
    ) VALUES (
        person_id, p_area, norm_p, d_area, norm_d, norm_r, norm_desc, req
    ) ON CONFLICT (customer_person_id, request_id) DO NOTHING RETURNING * INTO row_out;
    IF NOT FOUND THEN
        SELECT p.* INTO STRICT row_out
        FROM logistics.parcel_requests p
        WHERE p.customer_person_id = person_id AND p.request_id = req;
        IF (row_out.pickup_area_id, row_out.pickup_address, row_out.dropoff_area_id,
            row_out.dropoff_address, row_out.recipient_name, row_out.parcel_description)
            IS DISTINCT FROM (p_area, norm_p, d_area, norm_d, norm_r, norm_desc) THEN
            RAISE EXCEPTION 'parcel request ID already used for a different intent' USING ERRCODE = '23505';
        END IF;
    ELSE
        PERFORM geography.require_active_service_areas(p_area,d_area);
    END IF;
    RETURN logistics.parcel_json(row_out);
END;
$$;
-- +goose StatementEnd

-- +goose Down
-- Preserve existing requests and their original identities.
