-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.eligible_store_vehicle(p_captain bigint) RETURNS TABLE(vehicle_id bigint, selection_revision bigint, identity_revision bigint, vehicle_type text)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    sel fulfillment.vehicle_registry_selections;
    v fulfillment.registered_vehicles;
BEGIN
    PERFORM pg_advisory_xact_lock_shared(81312, 1);
    SELECT * INTO sel FROM fulfillment.vehicle_registry_selections WHERE captain_person_id = p_captain;
    IF NOT FOUND OR sel.vehicle_id IS NULL THEN RETURN; END IF;
    SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id = sel.vehicle_id;
    IF NOT FOUND OR v.captain_person_id <> p_captain OR v.verification_state <> 'verified' THEN RETURN; END IF;
    IF EXISTS (SELECT FROM fulfillment.registered_vehicle_holds h WHERE h.vehicle_id = v.id AND h.released_at IS NULL)
       OR EXISTS (SELECT FROM fulfillment.vehicle_safety_holds h WHERE h.captain_person_id = p_captain AND h.released_at IS NULL)
       OR EXISTS (SELECT FROM fulfillment.legacy_active_task_inventory i WHERE i.captain_person_id = p_captain AND i.resolved_at IS NULL)
       OR EXISTS (SELECT FROM fulfillment.vehicle_assignment_reservations r WHERE r.captain_person_id = p_captain AND r.released_at IS NULL)
    THEN RETURN; END IF;
    BEGIN
        PERFORM fulfillment.check_vehicle_assignment_policy('store', v, NULL);
    EXCEPTION WHEN serialization_failure THEN RETURN;
    END;
    RETURN QUERY SELECT v.id, sel.revision, v.identity_revision, v.vehicle_type;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.eligible_store_vehicle(p_captain bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.get_captain_vehicle(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    row_out fulfillment.captain_vehicles;
BEGIN
    SELECT c.person_id INTO cap_id
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id
    WHERE l.provider_subject = subject;
    IF cap_id IS NULL THEN
        RETURN NULL;
    END IF;
    SELECT * INTO row_out FROM fulfillment.captain_vehicles WHERE captain_person_id = cap_id;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    RETURN fulfillment.vehicle_json(row_out);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.get_captain_vehicle(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.get_captain_vehicle(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_registered_vehicles(subject uuid, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; result jsonb; selection jsonb;
BEGIN
 IF before_id IS NOT NULL AND before_id NOT BETWEEN 1 AND 9007199254740991 THEN
    RAISE EXCEPTION 'invalid cursor' USING ERRCODE='22023';
 END IF;
 actor:=fulfillment.vehicle_registry_captain(subject,false);
 IF actor IS NULL THEN RETURN NULL; END IF;
 PERFORM pg_advisory_xact_lock_shared(81312,1);
 SELECT jsonb_build_object('vehicleId',vehicle_id,'revision',revision) INTO selection
 FROM fulfillment.vehicle_registry_selections WHERE captain_person_id=actor;
 IF selection IS NULL THEN selection:=jsonb_build_object('vehicleId',NULL,'revision',0); END IF;
 WITH page AS MATERIALIZED (
    SELECT v AS vehicle,v.id FROM fulfillment.registered_vehicles v
    WHERE v.captain_person_id=actor AND (before_id IS NULL OR v.id<before_id)
    ORDER BY v.id DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((
    SELECT jsonb_agg(fulfillment.registered_vehicle_json(p.vehicle,false) ORDER BY p.id DESC)
    FROM (SELECT * FROM page ORDER BY id DESC LIMIT 50) p
 ),'[]'::jsonb),'more',(SELECT count(*)>50 FROM page),'selection',selection) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.list_registered_vehicles(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_registered_vehicles(subject uuid, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.operator_list_vehicles() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(
        fulfillment.vehicle_json(v) || jsonb_build_object('captainActive', c.active)
        ORDER BY (v.verification_state = 'pending') DESC, v.updated_at DESC, v.captain_person_id ASC
    ), '[]'::jsonb)
    FROM fulfillment.captain_vehicles v
    JOIN fulfillment.captains c ON c.person_id = v.captain_person_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.operator_list_vehicles() FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.operator_list_vehicles() TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.registered_vehicle_json(v fulfillment.registered_vehicles, operator_view boolean) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object(
    'id',v.id,'captainPersonId',v.captain_person_id,'revision',v.revision,'identityRevision',v.identity_revision,
    'vehicleType',v.vehicle_type,'plateNumber',v.plate_number,'makeModel',v.make_model,'color',v.color,
    'verificationState',v.verification_state,'reviewNote',v.review_note,
    'canonicalVehicleId',CASE WHEN operator_view THEN v.canonical_vehicle_id ELSE NULL END,
    'createdAt',v.created_at,'updatedAt',v.updated_at
 );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.registered_vehicle_json(v fulfillment.registered_vehicles, operator_view boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_json(v fulfillment.captain_vehicles) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'captainPersonId', v.captain_person_id,
        'vehicleType', v.vehicle_type,
        'plateNumber', v.plate_number,
        'makeModel', v.make_model,
        'color', v.color,
        'verificationState', v.verification_state,
        'reviewNote', v.review_note,
        'revision', v.revision,
        'updatedAt', v.updated_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.vehicle_json(v fulfillment.captain_vehicles) FROM PUBLIC;
