-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.check_vehicle_assignment_policy(service_name text, v fulfillment.registered_vehicles, ride_class text DEFAULT NULL::text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 PERFORM pg_advisory_xact_lock_shared(81312,1);
 PERFORM 1 FROM fulfillment.vehicle_service_policy_heads WHERE service=service_name FOR SHARE;
 RETURN fulfillment.vehicle_assignment_policy_snapshot(service_name,v,ride_class);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.check_vehicle_assignment_policy(service_name text, v fulfillment.registered_vehicles, ride_class text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.get_captain_vehicle_service_policy(subject uuid, service_name text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE cap_id bigint;
BEGIN
    cap_id := fulfillment.vehicle_registry_captain(subject, false);
    IF cap_id IS NULL THEN RETURN NULL; END IF;
    IF service_name NOT IN ('store', 'ride', 'parcel', 'shopping') THEN
        RAISE EXCEPTION 'invalid service' USING ERRCODE = '22023';
    END IF;
    RETURN fulfillment.vehicle_service_policy_json(service_name);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.get_captain_vehicle_service_policy(subject uuid, service_name text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.get_captain_vehicle_service_policy(subject uuid, service_name text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.get_operator_vehicle_service_policy(subject uuid, service_name text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint;
BEGIN
    actor := fulfillment.vehicle_assignment_actor(subject, 'policy');
    IF actor IS NULL THEN RAISE EXCEPTION 'policy publisher grant required' USING ERRCODE = '42501'; END IF;
    IF service_name NOT IN ('store', 'ride', 'parcel', 'shopping') THEN
        RAISE EXCEPTION 'invalid service' USING ERRCODE = '22023';
    END IF;
    RETURN fulfillment.vehicle_service_policy_json(service_name);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.get_operator_vehicle_service_policy(subject uuid, service_name text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.get_operator_vehicle_service_policy(subject uuid, service_name text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.publish_vehicle_service_policy(subject uuid, request_id uuid, service_name text, expected_version bigint, rules jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    head fulfillment.vehicle_service_policy_heads;
    intent jsonb;
    replay jsonb;
    next_version bigint;
    result jsonb;
BEGIN
    actor := fulfillment.vehicle_assignment_actor(subject, 'policy');
    IF actor IS NULL THEN RAISE EXCEPTION 'policy publisher grant required' USING ERRCODE = '42501'; END IF;
    PERFORM fulfillment.validate_vehicle_service_policy(service_name, rules);
    IF expected_version IS NULL OR expected_version < 0 THEN
        RAISE EXCEPTION 'invalid expected version' USING ERRCODE = '22023';
    END IF;
    intent := jsonb_build_object('service', service_name, 'version', expected_version, 'policy', rules);
    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.va_cmd:' || actor::text || ':' || request_id::text, 0));
    replay := fulfillment.vehicle_assignment_replay(actor, request_id, 'publish_service_policy', intent);
    IF replay IS NOT NULL THEN RETURN replay; END IF;

    SELECT * INTO head FROM fulfillment.vehicle_service_policy_heads
    WHERE service = service_name FOR UPDATE;
    IF head.version <> expected_version THEN
        RAISE EXCEPTION 'policy version conflict' USING ERRCODE = '40001';
    END IF;
    next_version := head.version + 1;
    INSERT INTO fulfillment.vehicle_service_policies(service, version, policy, published_by)
    VALUES (service_name, next_version, rules, actor);
    UPDATE fulfillment.vehicle_service_policy_heads
    SET version = next_version, updated_at = clock_timestamp()
    WHERE service = service_name;

    result := fulfillment.vehicle_service_policy_json(service_name);
    INSERT INTO fulfillment.vehicle_assignment_commands(actor_id, request_id, scope, command, result)
    VALUES (actor, request_id, 'publish_service_policy', intent, result);
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.publish_vehicle_service_policy(subject uuid, request_id uuid, service_name text, expected_version bigint, rules jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.publish_vehicle_service_policy(subject uuid, request_id uuid, service_name text, expected_version bigint, rules jsonb) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.validate_vehicle_service_policy(service_name text, rules jsonb) RETURNS void
    LANGUAGE plpgsql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    v_types jsonb;
    v_docs jsonb;
    v_tz text;
    v_item jsonb;
    v_type text;
    v_expiry text;
    v_seen_docs text[] := ARRAY[]::text[];
    v_rc jsonb;
    v_class text;
    v_class_types jsonb;
BEGIN
    IF service_name IS NULL OR service_name NOT IN ('store', 'ride', 'parcel', 'shopping') THEN
        RAISE EXCEPTION 'invalid service' USING ERRCODE = '22023';
    END IF;
    IF rules IS NULL OR jsonb_typeof(rules) <> 'object' THEN
        RAISE EXCEPTION 'invalid policy object' USING ERRCODE = '22023';
    END IF;
    IF NOT (rules ? 'vehicleTypes' AND rules ? 'documents' AND rules ? 'timeZone') THEN
        RAISE EXCEPTION 'missing required policy fields' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT FROM jsonb_object_keys(rules) k
               WHERE k NOT IN ('vehicleTypes', 'documents', 'timeZone', 'rideClasses')) THEN
        RAISE EXCEPTION 'unexpected policy field' USING ERRCODE = '22023';
    END IF;
    v_types := rules -> 'vehicleTypes';
    v_docs := rules -> 'documents';
    v_tz := rules ->> 'timeZone';
    IF jsonb_typeof(v_types) <> 'array' OR jsonb_array_length(v_types) > 4 THEN
        RAISE EXCEPTION 'invalid vehicleTypes' USING ERRCODE = '22023';
    END IF;
    FOR v_type IN SELECT jsonb_array_elements_text(v_types) LOOP
        IF v_type IS NULL OR v_type NOT IN ('bicycle', 'motorcycle', 'car', 'van') THEN
            RAISE EXCEPTION 'invalid vehicle type in policy' USING ERRCODE = '22023';
        END IF;
    END LOOP;
    IF v_tz IS NULL OR char_length(v_tz) NOT BETWEEN 1 AND 80 OR NOT EXISTS (
        SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name = v_tz
    ) THEN
        RAISE EXCEPTION 'invalid timezone in policy' USING ERRCODE = '22023';
    END IF;
    IF jsonb_typeof(v_docs) <> 'array' OR jsonb_array_length(v_docs) > 3 THEN
        RAISE EXCEPTION 'invalid documents rules' USING ERRCODE = '22023';
    END IF;
    FOR v_item IN SELECT jsonb_array_elements(v_docs) LOOP
        IF jsonb_typeof(v_item) <> 'object' OR NOT (v_item ? 'type' AND v_item ? 'expiry')
           OR EXISTS (SELECT FROM jsonb_object_keys(v_item) k WHERE k NOT IN ('type', 'expiry')) THEN
            RAISE EXCEPTION 'invalid document rule' USING ERRCODE = '22023';
        END IF;
        v_type := v_item ->> 'type';
        v_expiry := v_item ->> 'expiry';
        IF v_type IS NULL OR v_type NOT IN ('driver_license', 'vehicle_registration', 'insurance')
           OR v_expiry IS NULL OR v_expiry NOT IN ('ignore', 'inclusive', 'exclusive')
           OR v_type = ANY(v_seen_docs) THEN
            RAISE EXCEPTION 'invalid or duplicate document rule' USING ERRCODE = '22023';
        END IF;
        v_seen_docs := array_append(v_seen_docs, v_type);
    END LOOP;
    IF rules ? 'rideClasses' AND rules -> 'rideClasses' IS NOT NULL THEN
        IF service_name <> 'ride' OR jsonb_typeof(rules -> 'rideClasses') <> 'object' THEN
            RAISE EXCEPTION 'invalid rideClasses' USING ERRCODE = '22023';
        END IF;
        v_rc := rules -> 'rideClasses';
        FOR v_class IN SELECT jsonb_object_keys(v_rc) LOOP
            IF v_class NOT IN ('economy', 'comfort', 'motorcycle') THEN
                RAISE EXCEPTION 'invalid ride class' USING ERRCODE = '22023';
            END IF;
            v_class_types := v_rc -> v_class;
            IF jsonb_typeof(v_class_types) <> 'array' OR jsonb_array_length(v_class_types) > 4 THEN
                RAISE EXCEPTION 'invalid ride class vehicleTypes' USING ERRCODE = '22023';
            END IF;
            FOR v_type IN SELECT jsonb_array_elements_text(v_class_types) LOOP
                IF v_type IS NULL OR v_type NOT IN ('bicycle', 'motorcycle', 'car', 'van') THEN
                    RAISE EXCEPTION 'invalid ride class vehicle type' USING ERRCODE = '22023';
                END IF;
            END LOOP;
        END LOOP;
    END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.validate_vehicle_service_policy(service_name text, rules jsonb) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_assignment_policy_snapshot(service_name text, v fulfillment.registered_vehicles, ride_class text DEFAULT NULL::text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    head fulfillment.vehicle_service_policy_heads;
    pol fulfillment.vehicle_service_policies;
    v_rule jsonb;
    v_doc_type text;
    v_expiry text;
    v_today date;
    v_allowed boolean;
    v_doc_ok boolean;
BEGIN
    SELECT * INTO head FROM fulfillment.vehicle_service_policy_heads
    WHERE service = service_name;
    IF NOT FOUND OR head.version = 0 THEN
        RAISE EXCEPTION 'service vehicle policy not published' USING ERRCODE = '40001';
    END IF;
    SELECT * INTO pol FROM fulfillment.vehicle_service_policies
    WHERE service = service_name AND version = head.version;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'service vehicle policy missing' USING ERRCODE = '40001';
    END IF;

    v_allowed := EXISTS (
        SELECT 1 FROM jsonb_array_elements_text(pol.policy -> 'vehicleTypes') t(val)
        WHERE t.val = v.vehicle_type
    );
    IF NOT v_allowed THEN
        RAISE EXCEPTION 'vehicle type not allowed by service policy' USING ERRCODE = '40001';
    END IF;

    IF service_name = 'ride' AND ride_class IS NOT NULL THEN
        IF NOT (pol.policy ? 'rideClasses') OR NOT ((pol.policy -> 'rideClasses') ? ride_class) THEN
            RAISE EXCEPTION 'ride class not configured in service policy' USING ERRCODE = '40001';
        END IF;
        v_allowed := EXISTS (
            SELECT 1 FROM jsonb_array_elements_text((pol.policy -> 'rideClasses') -> ride_class) t(val)
            WHERE t.val = v.vehicle_type
        );
        IF NOT v_allowed THEN
            RAISE EXCEPTION 'vehicle type not allowed for ride class' USING ERRCODE = '40001';
        END IF;
    END IF;

    v_today := (clock_timestamp() AT TIME ZONE (pol.policy ->> 'timeZone'))::date;
    FOR v_rule IN SELECT jsonb_array_elements(pol.policy -> 'documents') LOOP
        v_doc_type := v_rule ->> 'type';
        v_expiry := v_rule ->> 'expiry';
        -- Only the latest logical document can establish eligibility.
        SELECT EXISTS (
            SELECT 1 FROM (
                SELECT d.* FROM fulfillment.assignment_documents d
                WHERE d.captain_person_id = v.captain_person_id AND d.doc_type = v_doc_type
                  AND ((v_doc_type = 'driver_license' AND d.vehicle_id IS NULL)
                    OR (v_doc_type <> 'driver_license' AND d.vehicle_id = v.id))
                ORDER BY d.id DESC LIMIT 1
            ) d
            WHERE d.state = 'verified'
              AND (v_doc_type = 'driver_license' OR d.identity_revision = v.identity_revision)
              AND (
                  v_expiry = 'ignore'
                  OR (v_expiry = 'inclusive' AND d.expires_on IS NOT NULL AND d.expires_on >= v_today)
                  OR (v_expiry = 'exclusive' AND d.expires_on IS NOT NULL AND d.expires_on > v_today)
              )
        ) INTO v_doc_ok;
        IF NOT v_doc_ok THEN
            RAISE EXCEPTION 'required vehicle document missing or expired' USING ERRCODE = '40001';
        END IF;
    END LOOP;
    RETURN pol.version;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.vehicle_assignment_policy_snapshot(service_name text, v fulfillment.registered_vehicles, ride_class text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_service_policy_json(service_name text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'service', h.service,
        'version', h.version,
        'policy', p.policy,
        'publishedAt', p.published_at
    )
    FROM fulfillment.vehicle_service_policy_heads h
    LEFT JOIN fulfillment.vehicle_service_policies p
        ON p.service = h.service AND p.version = h.version
    WHERE h.service = service_name;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.vehicle_service_policy_json(service_name text) FROM PUBLIC;
