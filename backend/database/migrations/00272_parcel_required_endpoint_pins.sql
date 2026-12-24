-- +goose Up
-- New parcel commitments require the two product-approved map points.
-- Stored coordinates remain nullable so historical requests stay truthful/readable.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.create_parcel_request(
    subject uuid,
    p_area bigint,
    p_addr text,
    d_area bigint,
    d_addr text,
    recip text,
    descr text,
    req uuid,
    p_item_type text,
    p_size_class text,
    p_weight_grams integer,
    p_fragile boolean,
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
    row_out logistics.parcel_requests;
    norm_p text := btrim(coalesce(p_addr, ''));
    norm_d text := btrim(coalesce(d_addr, ''));
    norm_r text := btrim(coalesce(recip, ''));
    norm_desc text := btrim(coalesce(descr, ''));
    norm_fragile boolean := coalesce(p_fragile, false);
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
       OR char_length(norm_d) NOT BETWEEN 1 AND 240 OR norm_d ~ '[[:cntrl:]]'
       OR char_length(norm_r) NOT BETWEEN 1 AND 100 OR norm_r ~ '[[:cntrl:]]'
       OR char_length(norm_desc) NOT BETWEEN 1 AND 200 OR norm_desc ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid parcel fields' USING ERRCODE = '22023';
    END IF;
    IF (norm_p_note IS NOT NULL AND (char_length(norm_p_note) > 160 OR norm_p_note ~ '[[:cntrl:]]'))
       OR (norm_d_note IS NOT NULL AND (char_length(norm_d_note) > 160 OR norm_d_note ~ '[[:cntrl:]]')) THEN
        RAISE EXCEPTION 'invalid parcel access note' USING ERRCODE = '22023';
    END IF;
    IF p_lat IS NULL OR p_lng IS NULL
       OR NOT (p_lat BETWEEN -90 AND 90)
       OR NOT (p_lng BETWEEN -180 AND 180) THEN
        RAISE EXCEPTION 'invalid pickup coordinates' USING ERRCODE = '22023';
    END IF;
    IF d_lat IS NULL OR d_lng IS NULL
       OR NOT (d_lat BETWEEN -90 AND 90)
       OR NOT (d_lng BETWEEN -180 AND 180) THEN
        RAISE EXCEPTION 'invalid dropoff coordinates' USING ERRCODE = '22023';
    END IF;
    IF p_item_type IS NOT NULL AND p_item_type NOT IN ('documents', 'food', 'electronics', 'clothing', 'other') THEN
        RAISE EXCEPTION 'invalid parcel item type' USING ERRCODE = '22023';
    END IF;
    IF p_size_class IS NOT NULL AND p_size_class NOT IN ('small', 'medium', 'large', 'oversized') THEN
        RAISE EXCEPTION 'invalid parcel size class' USING ERRCODE = '22023';
    END IF;
    IF p_weight_grams IS NOT NULL AND (p_weight_grams <= 0 OR p_weight_grams > 500000) THEN
        RAISE EXCEPTION 'invalid parcel weight' USING ERRCODE = '22023';
    END IF;
    INSERT INTO logistics.parcel_requests (
        customer_person_id, pickup_area_id, pickup_address, dropoff_area_id, dropoff_address,
        recipient_name, parcel_description, request_id,
        item_type, size_class, weight_grams, fragile,
        pickup_access_note, pickup_latitude, pickup_longitude,
        dropoff_access_note, dropoff_latitude, dropoff_longitude
    ) VALUES (
        person_id, p_area, norm_p, d_area, norm_d,
        norm_r, norm_desc, req,
        p_item_type, p_size_class, p_weight_grams, norm_fragile,
        norm_p_note, p_lat, p_lng,
        norm_d_note, d_lat, d_lng
    ) ON CONFLICT (customer_person_id, request_id) DO NOTHING RETURNING * INTO row_out;
    IF NOT FOUND THEN
        SELECT p.* INTO STRICT row_out
        FROM logistics.parcel_requests p
        WHERE p.customer_person_id = person_id AND p.request_id = req;
        IF (row_out.pickup_area_id, row_out.pickup_address, row_out.dropoff_area_id,
            row_out.dropoff_address, row_out.recipient_name, row_out.parcel_description,
            row_out.item_type, row_out.size_class, row_out.weight_grams, row_out.fragile,
            row_out.pickup_access_note, row_out.pickup_latitude, row_out.pickup_longitude,
            row_out.dropoff_access_note, row_out.dropoff_latitude, row_out.dropoff_longitude)
            IS DISTINCT FROM (p_area, norm_p, d_area, norm_d, norm_r, norm_desc,
            p_item_type, p_size_class, p_weight_grams, norm_fragile,
            norm_p_note, p_lat, p_lng, norm_d_note, d_lat, d_lng) THEN
            RAISE EXCEPTION 'parcel request ID already used for a different intent' USING ERRCODE = '23505';
        END IF;
    ELSE
        PERFORM geography.require_active_service_areas(p_area, d_area);
    END IF;
    RETURN logistics.parcel_json(row_out);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.create_parcel_request(uuid,bigint,text,bigint,text,text,text,uuid,text,text,integer,boolean,text,double precision,double precision,text,double precision,double precision) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION logistics.create_parcel_request(uuid,bigint,text,bigint,text,text,text,uuid,text,text,integer,boolean,text,double precision,double precision,text,double precision,double precision) TO scope_runtime;

-- Retire the historical delegation chain from 7 -> 8 -> 12 -> 18 arguments.
DROP FUNCTION logistics.create_parcel_request(uuid,bigint,text,bigint,text,text,text);
DROP FUNCTION logistics.create_parcel_request(uuid,bigint,text,bigint,text,text,text,uuid);
DROP FUNCTION logistics.create_parcel_request(uuid,bigint,text,bigint,text,text,text,uuid,text,text,integer,boolean);

-- +goose Down
-- Forward recovery preserves parcel requests and the required-pin writer.
