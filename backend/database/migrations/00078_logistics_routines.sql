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
CREATE FUNCTION logistics.captain_list_parcels(subject uuid) RETURNS jsonb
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
    SELECT EXISTS(SELECT 1 FROM fulfillment.vehicle_safety_holds h
      WHERE h.captain_person_id = cap_id AND h.released_at IS NULL) INTO has_hold;
    RETURN coalesce((
        SELECT jsonb_agg(CASE WHEN p.captain_person_id = cap_id THEN
          CASE WHEN p.status = 'in_transit' THEN logistics.parcel_json(p) || jsonb_build_object('handoffCode', p.handoff_code)
               ELSE logistics.parcel_json(p) END
          ELSE jsonb_build_object(
            'id', p.id, 'status', p.status, 'revision', p.revision,
            'pickupAreaId', p.pickup_area_id, 'dropoffAreaId', p.dropoff_area_id,
            'pickupAreaName', (SELECT a.name || ' — ' || c.name FROM geography.service_areas a JOIN geography.cities c ON c.id = a.city_id WHERE a.id = p.pickup_area_id),
            'dropoffAreaName', (SELECT a.name || ' — ' || c.name FROM geography.service_areas a JOIN geography.cities c ON c.id = a.city_id WHERE a.id = p.dropoff_area_id),
            'itemType', p.item_type, 'sizeClass', p.size_class, 'weightGrams', p.weight_grams, 'fragile', p.fragile,
            'quoteMinor', p.quote_minor, 'quoteCurrency', p.quote_currency, 'quoteExpiresAt', p.quote_expires_at,
            'createdAt', p.created_at, 'updatedAt', p.updated_at
          ) END ORDER BY p.id DESC)
        FROM logistics.parcel_requests p
        WHERE (p.status = 'quoted' AND p.quote_minor IS NOT NULL AND p.captain_person_id IS NULL AND p.quote_approved_revision = p.revision
               AND (p.quote_expires_at IS NULL OR p.quote_expires_at > statement_timestamp())
               AND NOT has_hold AND available_until > statement_timestamp()
               AND NOT EXISTS (
                   SELECT 1 FROM unnest(ARRAY[p.pickup_area_id, p.dropoff_area_id]) requested(id)
                   LEFT JOIN geography.service_areas a ON a.id = requested.id
                   LEFT JOIN geography.cities c ON c.id = a.city_id
                   WHERE a.active IS DISTINCT FROM true OR c.active IS DISTINCT FROM true
               ))
           OR p.captain_person_id = cap_id
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.captain_list_parcels(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.captain_list_parcels(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.captain_report_parcel_exception(subject uuid, target_id bigint, expected_revision bigint, reason text, note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    existing logistics.parcel_requests;
    norm_note text := btrim(coalesce(note, ''));
BEGIN
    SELECT c.person_id INTO cap_id
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject
    FOR SHARE OF c;
    IF cap_id IS NULL THEN
        RAISE EXCEPTION 'captain role required' USING ERRCODE = '42501';
    END IF;
    IF reason IS NULL OR reason NOT IN ('recipient_unavailable', 'invalid_address', 'recipient_refused', 'damaged', 'other') THEN
        RAISE EXCEPTION 'invalid parcel exception reason' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_note) > 240 OR norm_note ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid parcel exception note' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO existing FROM logistics.parcel_requests WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF expected_revision IS NULL OR existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'parcel revision conflict' USING ERRCODE = '40001';
    END IF;
    IF existing.status <> 'in_transit' OR existing.captain_person_id IS DISTINCT FROM cap_id THEN
        RAISE EXCEPTION 'invalid parcel exception transition' USING ERRCODE = '22023';
    END IF;
    UPDATE logistics.parcel_requests
    SET status = 'exception',
        exception_reason = reason,
        exception_note = norm_note,
        exception_count = exception_count + 1,
        exception_at = clock_timestamp(),
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE id = target_id
    RETURNING * INTO existing;
    RETURN logistics.parcel_json(existing);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.captain_report_parcel_exception(subject uuid, target_id bigint, expected_revision bigint, reason text, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.captain_report_parcel_exception(subject uuid, target_id bigint, expected_revision bigint, reason text, note text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.captain_transition_parcel(subject uuid, target_id bigint, expected_revision bigint, action text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT logistics.captain_transition_parcel_with_vehicle(subject, target_id, expected_revision, action, NULL, NULL, NULL);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.captain_transition_parcel(subject uuid, target_id bigint, expected_revision bigint, action text) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.captain_transition_parcel(subject uuid, target_id bigint, expected_revision bigint, action text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.captain_transition_parcel_with_vehicle(subject uuid, target_id bigint, expected_revision bigint, action text, p_vehicle_id bigint, p_selection_revision bigint, p_identity_revision bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    available_until timestamptz;
    existing logistics.parcel_requests;
    gate_active boolean;
    receipt jsonb;
    res_id bigint;
BEGIN
    IF action = 'deliver' THEN
        RAISE EXCEPTION 'customer confirmation required' USING ERRCODE = '40001';
    END IF;
    SELECT active INTO gate_active FROM fulfillment.vehicle_assignment_activation WHERE id = 1 FOR SHARE;
    SELECT c.person_id, c.available_until INTO cap_id, available_until
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject
    FOR SHARE OF c;
    IF cap_id IS NULL THEN
        RAISE EXCEPTION 'captain role required' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO existing FROM logistics.parcel_requests WHERE id = target_id FOR UPDATE;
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
    IF action = 'accept' AND existing.quote_expires_at IS NOT NULL AND existing.quote_expires_at <= clock_timestamp() THEN
        RAISE EXCEPTION 'parcel quote expired' USING ERRCODE = '40001';
    END IF;
    IF expected_revision IS NULL OR existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'parcel revision conflict' USING ERRCODE = '40001';
    END IF;
    IF action = 'accept'
       AND existing.status = 'quoted' AND existing.quote_minor IS NOT NULL
       AND existing.captain_person_id IS NULL AND existing.quote_approved_revision = existing.revision
       AND (existing.quote_expires_at IS NULL OR existing.quote_expires_at > clock_timestamp()) THEN
        BEGIN
            PERFORM geography.require_active_service_areas(existing.pickup_area_id, existing.dropoff_area_id);
        EXCEPTION WHEN invalid_parameter_value THEN
            RAISE EXCEPTION 'parcel service area unavailable' USING ERRCODE = '40001';
        END;
        res_id := NULL;
        IF gate_active THEN
            IF p_vehicle_id IS NULL OR p_selection_revision IS NULL OR p_identity_revision IS NULL THEN
                RAISE EXCEPTION 'vehicle binding required after activation' USING ERRCODE = '40001';
            END IF;
            receipt := fulfillment.reserve_vehicle_assignment(
                'parcel', target_id, existing.revision + 1, cap_id,
                p_vehicle_id, p_selection_revision, p_identity_revision, NULL
            );
            res_id := (receipt ->> 'reservationId')::bigint;
        END IF;
        UPDATE logistics.parcel_requests
        SET status = 'accepted', captain_person_id = cap_id, reservation_id = res_id,
            revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSIF action = 'pickup' AND existing.status = 'accepted' AND existing.captain_person_id = cap_id THEN
        UPDATE logistics.parcel_requests
        SET status = 'in_transit', revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSIF action = 'retry_delivery' AND existing.status = 'exception' AND existing.captain_person_id = cap_id THEN
        UPDATE logistics.parcel_requests
        SET status = 'in_transit', revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSIF action = 'mark_returned' AND existing.status = 'exception' AND existing.captain_person_id = cap_id THEN
        PERFORM fulfillment.finish_vehicle_assignment('parcel', target_id, existing.reservation_id, 'returned');
        UPDATE logistics.parcel_requests
        SET status = 'returned', revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSE
        RAISE EXCEPTION 'invalid parcel transition' USING ERRCODE = '22023';
    END IF;
    RETURN logistics.parcel_json(existing);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.captain_transition_parcel_with_vehicle(subject uuid, target_id bigint, expected_revision bigint, action text, p_vehicle_id bigint, p_selection_revision bigint, p_identity_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.captain_transition_parcel_with_vehicle(subject uuid, target_id bigint, expected_revision bigint, action text, p_vehicle_id bigint, p_selection_revision bigint, p_identity_revision bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.check_parcel_policy() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE p logistics.parcel_policy_versions;
BEGIN
  IF TG_OP='UPDATE' THEN
    IF NEW.parcel_policy_version IS DISTINCT FROM OLD.parcel_policy_version OR
       (OLD.parcel_policy_version IS NOT NULL AND
        (NEW.item_type,NEW.size_class,NEW.weight_grams) IS DISTINCT FROM (OLD.item_type,OLD.size_class,OLD.weight_grams))
    THEN RAISE EXCEPTION 'parcel policy commitment is immutable' USING ERRCODE='40001'; END IF;
    IF NEW.status<>'returned' OR OLD.status='returned' THEN RETURN NEW; END IF;
  END IF;
  IF NEW.parcel_policy_version IS NULL THEN RETURN NEW; END IF;
  SELECT * INTO STRICT p FROM logistics.parcel_policy_versions WHERE version=NEW.parcel_policy_version;
  IF TG_OP='INSERT' THEN
    IF NEW.item_type IS NULL OR NOT NEW.item_type=ANY(p.allowed_item_types)
       OR NEW.size_class IS NULL OR NOT NEW.size_class=ANY(p.allowed_size_classes)
       OR NEW.weight_grams IS NULL OR NEW.weight_grams>p.max_weight_grams THEN
      RAISE EXCEPTION 'parcel payload is not permitted by the published policy' USING ERRCODE='22023';
    END IF;
  ELSIF NEW.exception_reason IS NULL OR NOT NEW.exception_reason=ANY(p.return_reasons) THEN
    RAISE EXCEPTION 'parcel return is not permitted by the committed policy' USING ERRCODE='40001';
  END IF;
  RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.check_parcel_policy() FROM PUBLIC;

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

-- +goose StatementBegin
CREATE FUNCTION logistics.customer_parcel_history(subject uuid, before_id bigint, exact_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; active jsonb; items jsonb; more boolean;
BEGIN
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject;
 IF person IS NULL THEN RETURN NULL; END IF;
 SELECT coalesce(jsonb_agg(logistics.parcel_json(r) ORDER BY r.id DESC),'[]'::jsonb)
 INTO active FROM logistics.parcel_requests r
 WHERE r.customer_person_id=person AND r.status NOT IN ('delivered','returned','cancelled');
 SELECT coalesce(jsonb_agg(logistics.parcel_json(item) ORDER BY id DESC) FILTER (WHERE n<=20),'[]'::jsonb),
  count(*)>20 INTO items,more FROM (
   SELECT r AS item,r.id,row_number() OVER (ORDER BY r.id DESC) n
   FROM logistics.parcel_requests r WHERE r.customer_person_id=person
    AND r.status IN ('delivered','returned','cancelled') AND (before_id IS NULL OR r.id<before_id)
    AND (exact_id IS NULL OR r.id=exact_id) ORDER BY r.id DESC LIMIT 21
  ) page;
 RETURN jsonb_build_object('active',active,'items',items,'more',more);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.customer_parcel_history(subject uuid, before_id bigint, exact_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.customer_parcel_history(subject uuid, before_id bigint, exact_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.get_parcel_policy(subject uuid, operator_view boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE p logistics.parcel_policy_versions;
BEGIN
  IF logistics.parcel_policy_actor(subject,coalesce(operator_view,true)) IS NULL THEN
    RAISE EXCEPTION 'parcel policy access denied' USING ERRCODE='42501';
  END IF;
  SELECT v.* INTO p FROM logistics.parcel_policy_head h
    JOIN logistics.parcel_policy_versions v ON v.version=h.version WHERE h.singleton;
  IF NOT FOUND THEN RETURN 'null'::jsonb; END IF;
  RETURN logistics.parcel_policy_json(p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.get_parcel_policy(subject uuid, operator_view boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.get_parcel_policy(subject uuid, operator_view boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.get_parcel_submission(subject uuid, req uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT logistics.parcel_json(p)
    FROM identity.identity_links l
    JOIN logistics.parcel_requests p ON p.customer_person_id = l.person_id
    WHERE l.provider_subject = subject AND p.request_id = req;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.get_parcel_submission(subject uuid, req uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.get_parcel_submission(subject uuid, req uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.keep_parcel_policy_version() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  RAISE EXCEPTION 'parcel policy versions are immutable' USING ERRCODE='55000';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.keep_parcel_policy_version() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION logistics.list_customer_parcels(subject uuid) RETURNS jsonb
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
        SELECT jsonb_agg(logistics.parcel_json(p) ORDER BY p.id DESC)
        FROM logistics.parcel_requests p
        WHERE p.customer_person_id = person_id
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.list_customer_parcels(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.list_customer_parcels(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.operator_list_parcels() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(logistics.parcel_json(p) ORDER BY p.id DESC), '[]'::jsonb)
    FROM logistics.parcel_requests p;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.operator_list_parcels() FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.operator_list_parcels() TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.operator_resolve_parcel_exception(target_id bigint, expected_revision bigint, next_status text, note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    existing logistics.parcel_requests;
    norm_note text := btrim(coalesce(note, ''));
BEGIN
    IF next_status IS NULL OR next_status NOT IN ('returned', 'cancelled') THEN
        RAISE EXCEPTION 'invalid operator parcel exception resolution' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_note) > 240 OR norm_note ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid operator note' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO existing FROM logistics.parcel_requests WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF expected_revision IS NULL OR existing.revision <> expected_revision OR existing.status <> 'exception' THEN
        RAISE EXCEPTION 'parcel revision or exception status conflict' USING ERRCODE = '40001';
    END IF;
    PERFORM fulfillment.finish_vehicle_assignment('parcel', target_id, existing.reservation_id, next_status);
    UPDATE logistics.parcel_requests
    SET status = next_status, operator_note = norm_note,
        revision = revision + 1, updated_at = clock_timestamp()
    WHERE id = target_id RETURNING * INTO existing;
    RETURN logistics.parcel_json(existing);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.operator_resolve_parcel_exception(target_id bigint, expected_revision bigint, next_status text, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.operator_resolve_parcel_exception(target_id bigint, expected_revision bigint, next_status text, note text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.operator_update_parcel(target_id bigint, expected_revision bigint, next_status text, q_minor bigint, q_currency text, note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    existing logistics.parcel_requests;
    norm_currency text := nullif(upper(btrim(q_currency)), '');
    norm_note text := btrim(coalesce(note, ''));
BEGIN
    IF next_status IS NULL OR next_status NOT IN ('quoted', 'cancelled') THEN
        RAISE EXCEPTION 'invalid operator parcel action' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_note) > 240 OR norm_note ~ '[[:cntrl:]]'
       OR (q_minor IS NULL) <> (norm_currency IS NULL)
       OR (q_minor IS NOT NULL AND (q_minor < 0 OR norm_currency !~ '^[A-Z]{3}$'))
       OR (next_status = 'quoted' AND q_minor IS NULL) THEN
        RAISE EXCEPTION 'invalid parcel quote or note' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO existing FROM logistics.parcel_requests WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF expected_revision IS NULL OR existing.revision <> expected_revision
       OR existing.status NOT IN ('requested', 'quoted') OR existing.captain_person_id IS NOT NULL THEN
        RAISE EXCEPTION 'parcel revision or custody conflict' USING ERRCODE = '40001';
    END IF;
    IF next_status = 'cancelled' AND q_minor IS NOT NULL
       AND (q_minor IS DISTINCT FROM existing.quote_minor OR norm_currency IS DISTINCT FROM existing.quote_currency) THEN
        RAISE EXCEPTION 'cancellation cannot change quote' USING ERRCODE = '22023';
    END IF;
    IF next_status = 'quoted' THEN
        BEGIN
            PERFORM geography.require_active_service_areas(existing.pickup_area_id, existing.dropoff_area_id);
        EXCEPTION WHEN invalid_parameter_value THEN
            RAISE EXCEPTION 'parcel service area unavailable' USING ERRCODE = '40001';
        END;
    END IF;
    UPDATE logistics.parcel_requests
    SET status = next_status,
        quote_minor = CASE WHEN next_status = 'quoted' THEN q_minor ELSE existing.quote_minor END,
        quote_expires_at = NULL,
        quote_currency = CASE WHEN next_status = 'quoted' THEN norm_currency ELSE existing.quote_currency END,
        operator_note = norm_note, quote_approved_revision = NULL, revision = revision + 1, updated_at = clock_timestamp()
    WHERE id = target_id RETURNING * INTO existing;
    RETURN logistics.parcel_json(existing);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.operator_update_parcel(target_id bigint, expected_revision bigint, next_status text, q_minor bigint, q_currency text, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.operator_update_parcel(target_id bigint, expected_revision bigint, next_status text, q_minor bigint, q_currency text, note text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.operator_update_parcel_expiry(target_id bigint, expected_revision bigint, next_status text, q_minor bigint, q_currency text, note text, expires_at timestamp with time zone) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb; p logistics.parcel_requests;
BEGIN
 IF expires_at IS NOT NULL AND (next_status<>'quoted' OR expires_at<=clock_timestamp()) THEN
  RAISE EXCEPTION 'invalid quote deadline' USING ERRCODE='22023';
 END IF;
 result:=logistics.operator_update_parcel(target_id,expected_revision,next_status,q_minor,q_currency,note);
 IF result IS NULL THEN RETURN NULL; END IF;
 IF next_status='quoted' AND expires_at IS NOT NULL THEN
  IF expires_at<=clock_timestamp() THEN RAISE EXCEPTION 'quote deadline passed' USING ERRCODE='22023'; END IF;
  UPDATE logistics.parcel_requests SET quote_expires_at=expires_at WHERE id=target_id RETURNING * INTO p;
  RETURN logistics.parcel_json(p);
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.operator_update_parcel_expiry(target_id bigint, expected_revision bigint, next_status text, q_minor bigint, q_currency text, note text, expires_at timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.operator_update_parcel_expiry(target_id bigint, expected_revision bigint, next_status text, q_minor bigint, q_currency text, note text, expires_at timestamp with time zone) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.parcel_json(p logistics.parcel_requests) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', p.id, 'customerPersonId', p.customer_person_id, 'captainPersonId', p.captain_person_id,
        'pickupAreaId', p.pickup_area_id, 'pickupAddress', p.pickup_address,
        'pickupAccessNote', p.pickup_access_note, 'pickupLatitude', p.pickup_latitude, 'pickupLongitude', p.pickup_longitude,
        'dropoffAreaId', p.dropoff_area_id, 'dropoffAddress', p.dropoff_address,
        'dropoffAccessNote', p.dropoff_access_note, 'dropoffLatitude', p.dropoff_latitude, 'dropoffLongitude', p.dropoff_longitude,
        'recipientName', p.recipient_name, 'parcelDescription', p.parcel_description,
        'itemType', p.item_type, 'sizeClass', p.size_class, 'weightGrams', p.weight_grams, 'fragile', p.fragile,
        'status', p.status, 'quoteMinor', p.quote_minor, 'quoteCurrency', p.quote_currency, 'quoteExpiresAt', p.quote_expires_at,
        'operatorNote', p.operator_note, 'quoteApproved', p.quote_approved_revision IS NOT NULL,
        'exceptionReason', p.exception_reason, 'exceptionNote', p.exception_note, 'exceptionCount', p.exception_count,
        'exceptionAt', p.exception_at, 'revision', p.revision, 'createdAt', p.created_at, 'updatedAt', p.updated_at,
        'parcelPolicyVersion', p.parcel_policy_version,
        'parcelPolicyReturnReasons', (SELECT to_jsonb(v.return_reasons)
            FROM logistics.parcel_policy_versions v WHERE v.version = p.parcel_policy_version)
    ) || CASE WHEN p.reservation_id IS NULL THEN '{}'::jsonb ELSE jsonb_strip_nulls(jsonb_build_object('assignedVehicle', (SELECT jsonb_build_object(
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
      WHERE vr.id = p.reservation_id AND vr.kind = 'parcel' AND vr.task_id = p.id))) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.parcel_json(p logistics.parcel_requests) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION logistics.parcel_policy_actor(subject uuid, require_operator boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint;
BEGIN
  IF require_operator THEN
    SELECT o.person_id INTO actor FROM identity.identity_links l
      JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
      WHERE l.provider_subject=subject FOR SHARE OF l,o;
  ELSE
    SELECT l.person_id INTO actor FROM identity.identity_links l WHERE l.provider_subject=subject;
  END IF;
  RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.parcel_policy_actor(subject uuid, require_operator boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION logistics.parcel_policy_json(p logistics.parcel_policy_versions) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
  SELECT jsonb_build_object('version',p.version,'allowedItemTypes',p.allowed_item_types,
    'allowedSizeClasses',p.allowed_size_classes,'maxWeightGrams',p.max_weight_grams,
    'returnReasons',p.return_reasons,'publishedAt',p.published_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.parcel_policy_json(p logistics.parcel_policy_versions) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION logistics.publish_parcel_policy(subject uuid, request_key uuid, expected_version bigint, item_types text[], size_classes text[], max_grams integer, reasons text[]) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; current_version bigint; p logistics.parcel_policy_versions;
  items text[]; sizes text[]; returns text[];
BEGIN
  actor:=logistics.parcel_policy_actor(subject,true);
  IF actor IS NULL THEN RAISE EXCEPTION 'operator required' USING ERRCODE='42501'; END IF;
  IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'
    OR expected_version IS NULL OR expected_version NOT BETWEEN 0 AND 9007199254740990
    OR item_types IS NULL OR cardinality(item_types)=0 OR array_ndims(item_types)<>1
    OR array_position(item_types,NULL) IS NOT NULL
    OR NOT item_types <@ ARRAY['documents','food','electronics','clothing','other']::text[]
    OR size_classes IS NULL OR cardinality(size_classes)=0 OR array_ndims(size_classes)<>1
    OR array_position(size_classes,NULL) IS NOT NULL
    OR NOT size_classes <@ ARRAY['small','medium','large','oversized']::text[]
    OR max_grams IS NULL OR max_grams NOT BETWEEN 1 AND 500000
    OR reasons IS NULL OR (cardinality(reasons)>0 AND array_ndims(reasons)<>1)
    OR array_position(reasons,NULL) IS NOT NULL
    OR NOT reasons <@ ARRAY['recipient_unavailable','invalid_address','recipient_refused','damaged','other']::text[]
  THEN RAISE EXCEPTION 'invalid parcel policy' USING ERRCODE='22023'; END IF;
  SELECT array_agg(DISTINCT x ORDER BY x) INTO items FROM unnest(item_types) x;
  SELECT array_agg(DISTINCT x ORDER BY x) INTO sizes FROM unnest(size_classes) x;
  SELECT coalesce(array_agg(DISTINCT x ORDER BY x),ARRAY[]::text[]) INTO returns FROM unnest(reasons) x;
  SELECT coalesce(h.version,0) INTO current_version FROM logistics.parcel_policy_head h WHERE h.singleton FOR UPDATE;
  SELECT * INTO p FROM logistics.parcel_policy_versions v WHERE v.request_id=request_key;
  IF FOUND THEN
    IF (p.previous_version,p.allowed_item_types,p.allowed_size_classes,p.max_weight_grams,p.return_reasons,p.published_by)
      IS DISTINCT FROM (expected_version,items,sizes,max_grams,returns,actor)
    THEN RAISE EXCEPTION 'conflicting parcel policy request' USING ERRCODE='23505'; END IF;
    RETURN logistics.parcel_policy_json(p);
  END IF;
  IF current_version<>expected_version THEN
    RAISE EXCEPTION 'parcel policy version changed' USING ERRCODE='40001';
  END IF;
  INSERT INTO logistics.parcel_policy_versions(request_id,previous_version,allowed_item_types,allowed_size_classes,
    max_weight_grams,return_reasons,published_by)
  VALUES(request_key,expected_version,items,sizes,max_grams,returns,actor) RETURNING * INTO p;
  UPDATE logistics.parcel_policy_head SET version=p.version WHERE singleton;
  RETURN logistics.parcel_policy_json(p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.publish_parcel_policy(subject uuid, request_key uuid, expected_version bigint, item_types text[], size_classes text[], max_grams integer, reasons text[]) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.publish_parcel_policy(subject uuid, request_key uuid, expected_version bigint, item_types text[], size_classes text[], max_grams integer, reasons text[]) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.rotate_parcel_handoff() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    NEW.handoff_code:=CASE WHEN NEW.status='in_transit' THEN left(gen_random_uuid()::text,8) END;
    NEW.proof_retry_after:=NULL;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.rotate_parcel_handoff() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION logistics.snapshot_parcel_policy() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  -- Serialize publication with new commitments. A duplicate insert can run
  -- this trigger, but only an actual insertion runs the validation trigger.
  SELECT h.version INTO NEW.parcel_policy_version FROM logistics.parcel_policy_head h WHERE h.singleton FOR SHARE;
  RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.snapshot_parcel_policy() FROM PUBLIC;
