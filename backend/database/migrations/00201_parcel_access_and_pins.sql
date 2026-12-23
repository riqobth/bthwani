-- +goose Up
-- Add optional independent pickup/drop-off access details and map pin coordinates
-- to logistics.parcel_requests. Unassigned Captain offers keep these private.
ALTER TABLE logistics.parcel_requests
    ADD COLUMN pickup_access_note text,
    ADD COLUMN dropoff_access_note text,
    ADD COLUMN pickup_latitude double precision,
    ADD COLUMN pickup_longitude double precision,
    ADD COLUMN dropoff_latitude double precision,
    ADD COLUMN dropoff_longitude double precision;

ALTER TABLE logistics.parcel_requests
    ADD CONSTRAINT parcel_requests_pickup_access_note_check
        CHECK (pickup_access_note IS NULL OR (char_length(pickup_access_note) BETWEEN 1 AND 160 AND pickup_access_note !~ '[[:cntrl:]]')),
    ADD CONSTRAINT parcel_requests_dropoff_access_note_check
        CHECK (dropoff_access_note IS NULL OR (char_length(dropoff_access_note) BETWEEN 1 AND 160 AND dropoff_access_note !~ '[[:cntrl:]]')),
    ADD CONSTRAINT parcel_requests_pickup_pin_check
        CHECK (
            (pickup_latitude IS NULL AND pickup_longitude IS NULL)
            OR (
                pickup_latitude IS NOT NULL AND pickup_longitude IS NOT NULL
                AND pickup_latitude = pickup_latitude AND pickup_longitude = pickup_longitude
                AND pickup_latitude BETWEEN -90 AND 90
                AND pickup_longitude BETWEEN -180 AND 180
            )
        ),
    ADD CONSTRAINT parcel_requests_dropoff_pin_check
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
CREATE OR REPLACE FUNCTION logistics.parcel_json(p logistics.parcel_requests)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
    SELECT jsonb_build_object(
        'id', p.id,
        'customerPersonId', p.customer_person_id,
        'captainPersonId', p.captain_person_id,
        'pickupAreaId', p.pickup_area_id,
        'pickupAddress', p.pickup_address,
        'pickupAccessNote', p.pickup_access_note,
        'pickupLatitude', p.pickup_latitude,
        'pickupLongitude', p.pickup_longitude,
        'dropoffAreaId', p.dropoff_area_id,
        'dropoffAddress', p.dropoff_address,
        'dropoffAccessNote', p.dropoff_access_note,
        'dropoffLatitude', p.dropoff_latitude,
        'dropoffLongitude', p.dropoff_longitude,
        'recipientName', p.recipient_name,
        'parcelDescription', p.parcel_description,
        'itemType', p.item_type,
        'sizeClass', p.size_class,
        'weightGrams', p.weight_grams,
        'fragile', p.fragile,
        'status', p.status,
        'quoteMinor', p.quote_minor,
        'quoteCurrency', p.quote_currency,
        'quoteExpiresAt', p.quote_expires_at,
        'operatorNote', p.operator_note,
        'quoteApproved', p.quote_approved_revision IS NOT NULL,
        'exceptionReason', p.exception_reason,
        'exceptionNote', p.exception_note,
        'exceptionCount', p.exception_count,
        'exceptionAt', p.exception_at,
        'revision', p.revision,
        'createdAt', p.created_at,
        'updatedAt', p.updated_at
    );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION logistics.create_parcel_request(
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
    IF (p_lat IS NULL) IS DISTINCT FROM (p_lng IS NULL)
       OR (p_lat IS NOT NULL AND (p_lat <> p_lat OR p_lng <> p_lng OR p_lat < -90 OR p_lat > 90 OR p_lng < -180 OR p_lng > 180)) THEN
        RAISE EXCEPTION 'invalid pickup coordinates' USING ERRCODE = '22023';
    END IF;
    IF (d_lat IS NULL) IS DISTINCT FROM (d_lng IS NULL)
       OR (d_lat IS NOT NULL AND (d_lat <> d_lat OR d_lng <> d_lng OR d_lat < -90 OR d_lat > 90 OR d_lng < -180 OR d_lng > 180)) THEN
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

-- Keep legacy 12-arg signature delegating cleanly to the 18-arg function.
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
    p_fragile boolean
)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT logistics.create_parcel_request(
        subject, p_area, p_addr, d_area, d_addr, recip, descr, req,
        p_item_type, p_size_class, p_weight_grams, p_fragile,
        NULL::text, NULL::double precision, NULL::double precision,
        NULL::text, NULL::double precision, NULL::double precision
    );
$$;
-- +goose StatementEnd

-- +goose Down
-- Preserve parcel access details and pin coordinate columns through forward recovery.
