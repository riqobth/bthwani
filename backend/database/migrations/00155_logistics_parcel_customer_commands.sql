-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION logistics.approve_customer_parcel_quote(subject uuid, target_id bigint, expected_revision bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; p logistics.parcel_requests%ROWTYPE;
BEGIN
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF person IS NULL THEN RETURN NULL; END IF;
 SELECT * INTO p FROM logistics.parcel_requests WHERE id=target_id AND customer_person_id=person FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF expected_revision IS NULL OR expected_revision<1 OR expected_revision=9223372036854775807 THEN RAISE EXCEPTION 'invalid revision' USING ERRCODE='22023'; END IF;
 IF p.quote_approved_revision=expected_revision+1 THEN RETURN logistics.parcel_json(p); END IF;
 IF p.revision<>expected_revision OR p.status<>'quoted' OR p.quote_minor IS NULL OR p.captain_person_id IS NOT NULL OR (p.quote_expires_at IS NOT NULL AND p.quote_expires_at<=clock_timestamp()) THEN
  RAISE EXCEPTION 'parcel quote changed' USING ERRCODE='40001';
 END IF;
 BEGIN
  PERFORM geography.require_active_service_areas(p.pickup_area_id,p.dropoff_area_id);
 EXCEPTION WHEN invalid_parameter_value THEN
  RAISE EXCEPTION 'parcel service area unavailable' USING ERRCODE='40001';
 END;
 UPDATE logistics.parcel_requests SET quote_approved_revision=revision+1,revision=revision+1,
  updated_at=clock_timestamp() WHERE id=target_id RETURNING * INTO p;
 RETURN logistics.parcel_json(p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.approve_customer_parcel_quote(subject uuid, target_id bigint, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.approve_customer_parcel_quote(subject uuid, target_id bigint, expected_revision bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.cancel_customer_parcel(subject uuid, target_id bigint, expected_revision bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    person_id bigint;
    existing logistics.parcel_requests;
BEGIN
    SELECT l.person_id INTO person_id FROM identity.identity_links l WHERE l.provider_subject = subject;
    IF person_id IS NULL THEN
        RETURN NULL;
    END IF;
    SELECT * INTO existing FROM logistics.parcel_requests WHERE id = target_id AND customer_person_id = person_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'parcel revision conflict' USING ERRCODE = '40001';
    END IF;
    IF existing.status NOT IN ('requested', 'quoted') THEN
        RAISE EXCEPTION 'parcel cannot be cancelled in current state' USING ERRCODE = '22023';
    END IF;
    UPDATE logistics.parcel_requests
    SET status = 'cancelled', quote_approved_revision = NULL,
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE id = target_id
    RETURNING * INTO existing;
    RETURN logistics.parcel_json(existing);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.cancel_customer_parcel(subject uuid, target_id bigint, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.cancel_customer_parcel(subject uuid, target_id bigint, expected_revision bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.confirm_customer_parcel_delivery(subject uuid, target_id bigint, expected_revision bigint, proof text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    person bigint;
    p logistics.parcel_requests%ROWTYPE;
BEGIN
    SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject = subject FOR SHARE;
    IF person IS NULL THEN RETURN NULL; END IF;
    SELECT * INTO p FROM logistics.parcel_requests WHERE id = target_id AND customer_person_id = person FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF expected_revision IS NULL OR expected_revision < 1 OR expected_revision = 9223372036854775807
       OR proof IS NULL OR proof !~ '^[0-9a-f]{8}$' THEN
        RAISE EXCEPTION 'invalid confirmation' USING ERRCODE = '22023';
    END IF;
    IF p.status = 'delivered' AND p.revision = expected_revision + 1 THEN RETURN logistics.parcel_json(p); END IF;
    IF p.status <> 'in_transit' OR p.revision <> expected_revision THEN
        RAISE EXCEPTION 'parcel changed' USING ERRCODE = '40001';
    END IF;
    IF p.proof_retry_after > clock_timestamp() THEN RETURN '{"proofRejected":true}'::jsonb; END IF;
    IF p.handoff_code IS DISTINCT FROM proof THEN
        UPDATE logistics.parcel_requests SET proof_retry_after = clock_timestamp() + interval '3 seconds' WHERE id = target_id;
        RETURN '{"proofRejected":true}'::jsonb;
    END IF;
    PERFORM fulfillment.finish_vehicle_assignment('parcel', target_id, p.reservation_id, 'delivered');
    UPDATE logistics.parcel_requests SET status = 'delivered', revision = revision + 1, updated_at = clock_timestamp()
    WHERE id = target_id RETURNING * INTO p;
    RETURN logistics.parcel_json(p);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.confirm_customer_parcel_delivery(subject uuid, target_id bigint, expected_revision bigint, proof text) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.confirm_customer_parcel_delivery(subject uuid, target_id bigint, expected_revision bigint, proof text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.create_parcel_request(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, recip text, descr text, req uuid, p_item_type text, p_size_class text, p_weight_grams integer, p_fragile boolean, p_access_note text, p_lat double precision, p_lng double precision, d_access_note text, d_lat double precision, d_lng double precision) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION logistics.create_parcel_request(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, recip text, descr text, req uuid, p_item_type text, p_size_class text, p_weight_grams integer, p_fragile boolean, p_access_note text, p_lat double precision, p_lng double precision, d_access_note text, d_lat double precision, d_lng double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.create_parcel_request(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, recip text, descr text, req uuid, p_item_type text, p_size_class text, p_weight_grams integer, p_fragile boolean, p_access_note text, p_lat double precision, p_lng double precision, d_access_note text, d_lat double precision, d_lng double precision) TO scope_runtime;
