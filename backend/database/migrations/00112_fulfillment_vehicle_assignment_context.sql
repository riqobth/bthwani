-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.get_captain_vehicle_assignment_context(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    gate fulfillment.vehicle_assignment_activation;
    sel fulfillment.vehicle_registry_selections;
    v fulfillment.registered_vehicles;
BEGIN
    cap_id := fulfillment.vehicle_registry_captain(subject, false);
    IF cap_id IS NULL THEN RETURN NULL; END IF;
    SELECT * INTO gate FROM fulfillment.vehicle_assignment_activation WHERE id = 1;
    SELECT * INTO sel FROM fulfillment.vehicle_registry_selections WHERE captain_person_id = cap_id;
    IF sel.vehicle_id IS NOT NULL THEN
        SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id = sel.vehicle_id;
    END IF;
    RETURN jsonb_build_object(
        'active', gate.active,
        'revision', gate.revision,
        'selection', jsonb_build_object(
            'vehicleId', sel.vehicle_id,
            'revision', coalesce(sel.revision, 0)
        ),
        'identityRevision', v.identity_revision
    );
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.get_captain_vehicle_assignment_context(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.get_captain_vehicle_assignment_context(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.get_vehicle_assignment_activation(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    gate fulfillment.vehicle_assignment_activation;
BEGIN
    actor := fulfillment.vehicle_assignment_actor(subject, 'operator');
    IF actor IS NULL THEN RAISE EXCEPTION 'assignment operator grant required' USING ERRCODE = '42501'; END IF;
    SELECT * INTO gate FROM fulfillment.vehicle_assignment_activation WHERE id = 1;
    RETURN jsonb_build_object('active', gate.active, 'revision', gate.revision);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.get_vehicle_assignment_activation(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.get_vehicle_assignment_activation(subject uuid) TO scope_runtime;
