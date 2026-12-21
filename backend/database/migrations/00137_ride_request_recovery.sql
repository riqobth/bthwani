-- +goose Up
ALTER TABLE mobility.rides ADD COLUMN request_id uuid, ADD UNIQUE (customer_person_id,request_id);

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
    IF req = '00000000-0000-0000-0000-000000000000'::uuid THEN
        RAISE EXCEPTION 'invalid request ID' USING ERRCODE = '22023';
    END IF;
    INSERT INTO mobility.rides (customer_person_id, pickup_area_id, pickup_address, dropoff_area_id, dropoff_address, vehicle_class, request_id)
    VALUES (person_id, p_area, norm_p, d_area, norm_d, v_class, req)
    ON CONFLICT (customer_person_id, request_id) DO NOTHING RETURNING * INTO row_out;
    IF NOT FOUND THEN
        SELECT r.* INTO STRICT row_out FROM mobility.rides r
        WHERE r.customer_person_id=person_id AND r.request_id=req;
        IF (row_out.pickup_area_id,row_out.pickup_address,row_out.dropoff_area_id,row_out.dropoff_address,row_out.vehicle_class)
           IS DISTINCT FROM (p_area,norm_p,d_area,norm_d,v_class) THEN
            RAISE EXCEPTION 'ride request ID already used for a different intent' USING ERRCODE = '23505';
        END IF;
    ELSE
        PERFORM geography.require_active_service_areas(p_area,d_area);
    END IF;
    RETURN mobility.ride_json(row_out);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.request_ride(uuid,bigint,text,bigint,text,text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION mobility.request_ride(uuid,bigint,text,bigint,text,text,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.request_ride(subject uuid,p_area bigint,p_addr text,d_area bigint,d_addr text,v_class text)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT mobility.request_ride(subject,p_area,p_addr,d_area,d_addr,v_class,NULL::uuid);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION mobility.get_ride_submission(subject uuid,req uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT mobility.ride_json(r) FROM identity.identity_links l
    JOIN mobility.rides r ON r.customer_person_id=l.person_id
    WHERE l.provider_subject=subject AND r.request_id=req;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.get_ride_submission(uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION mobility.get_ride_submission(uuid,uuid) TO scope_runtime;

-- +goose Down
-- Preserve request identities and existing rides during forward recovery.
