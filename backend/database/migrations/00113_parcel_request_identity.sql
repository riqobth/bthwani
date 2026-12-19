-- +goose Up
ALTER TABLE logistics.parcel_requests
    ADD COLUMN request_id uuid,
    ADD UNIQUE (customer_person_id, request_id);

-- +goose StatementBegin
CREATE FUNCTION logistics.create_parcel_request(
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
    END IF;
    RETURN logistics.parcel_json(row_out);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.create_parcel_request(uuid, bigint, text, bigint, text, text, text, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION logistics.create_parcel_request(uuid, bigint, text, bigint, text, text, text, uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.create_parcel_request(
    subject uuid, p_area bigint, p_addr text, d_area bigint,
    d_addr text, recip text, descr text
) RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT logistics.create_parcel_request(subject, p_area, p_addr, d_area, d_addr, recip, descr, NULL::uuid);
$$;
-- +goose StatementEnd

-- +goose Down
-- Forward recovery preserves issued request keys and parcel history.
