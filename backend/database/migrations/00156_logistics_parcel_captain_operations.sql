-- +goose Up
SET LOCAL check_function_bodies = off;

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
    SELECT EXISTS(
      SELECT 1 FROM fulfillment.vehicle_registry_selections sel
      JOIN fulfillment.registered_vehicle_holds h ON h.vehicle_id = sel.vehicle_id AND h.released_at IS NULL
      WHERE sel.captain_person_id = cap_id
    ) INTO has_hold;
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
        IF EXISTS (
            SELECT 1 FROM fulfillment.vehicle_registry_selections sel
            JOIN fulfillment.registered_vehicle_holds h ON h.vehicle_id = sel.vehicle_id AND h.released_at IS NULL
            WHERE sel.captain_person_id = cap_id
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
