-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.register_vehicle(subject uuid, request_id uuid, vehicle_type text, plate text, model text, color text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; intent jsonb; result jsonb; v fulfillment.registered_vehicles;
BEGIN
 actor:=fulfillment.vehicle_registry_captain(subject,true);
 IF actor IS NULL THEN RETURN NULL; END IF;
 IF NOT fulfillment.vehicle_registry_fields_valid(vehicle_type,plate,model,color) THEN
    RAISE EXCEPTION 'invalid vehicle fields' USING ERRCODE='22023';
 END IF;
 intent:=jsonb_build_array('register',vehicle_type,plate,model,color);
 PERFORM pg_advisory_xact_lock(81312,1);
 result:=fulfillment.vehicle_registry_replay(actor,request_id,intent);
 IF result IS NOT NULL THEN RETURN result; END IF;
 INSERT INTO fulfillment.registered_vehicles(captain_person_id,vehicle_type,plate_number,make_model,color)
 VALUES(actor,vehicle_type,plate,model,color) RETURNING * INTO v;
 result:=fulfillment.registered_vehicle_json(v,false);
 INSERT INTO fulfillment.vehicle_registry_commands(actor_id,request_id,command,result) VALUES(actor,request_id,intent,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.register_vehicle(subject uuid, request_id uuid, vehicle_type text, plate text, model text, color text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.register_vehicle(subject uuid, request_id uuid, vehicle_type text, plate text, model text, color text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.update_registered_vehicle(subject uuid, request_id uuid, vehicle_id bigint, expected_revision bigint, vehicle_type text, plate text, model text, color text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; intent jsonb; result jsonb; v fulfillment.registered_vehicles; changed_identity boolean;
BEGIN
 actor:=fulfillment.vehicle_registry_captain(subject,true);
 IF actor IS NULL THEN RETURN NULL; END IF;
 IF vehicle_id IS NULL OR vehicle_id NOT BETWEEN 1 AND 9007199254740991 OR expected_revision IS NULL OR expected_revision<1
 OR NOT fulfillment.vehicle_registry_fields_valid(vehicle_type,plate,model,color) THEN
    RAISE EXCEPTION 'invalid vehicle update' USING ERRCODE='22023';
 END IF;
 intent:=jsonb_build_array('update',vehicle_id,expected_revision,vehicle_type,plate,model,color);
 PERFORM pg_advisory_xact_lock(81312,1);
 result:=fulfillment.vehicle_registry_replay(actor,request_id,intent);
 IF result IS NOT NULL THEN RETURN result; END IF;
 SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id=vehicle_id AND captain_person_id=actor FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF v.revision<>expected_revision THEN RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE='40001'; END IF;
 changed_identity:=(v.vehicle_type,v.plate_number,v.make_model) IS DISTINCT FROM (vehicle_type,plate,model);
 UPDATE fulfillment.registered_vehicles SET
   vehicle_type=update_registered_vehicle.vehicle_type,plate_number=plate,make_model=model,color=update_registered_vehicle.color,
   identity_revision=identity_revision+CASE WHEN changed_identity THEN 1 ELSE 0 END,
   verification_state=CASE WHEN changed_identity THEN 'pending' ELSE verification_state END,
   review_note=CASE WHEN changed_identity THEN NULL ELSE review_note END,
   canonical_vehicle_id=CASE WHEN changed_identity THEN NULL ELSE canonical_vehicle_id END,
   revision=revision+1,updated_at=clock_timestamp()
 WHERE id=vehicle_id RETURNING * INTO v;
 IF changed_identity THEN
    UPDATE fulfillment.vehicle_registry_selections s SET vehicle_id=NULL,revision=s.revision+1,updated_at=clock_timestamp()
    WHERE s.vehicle_id=update_registered_vehicle.vehicle_id;
 END IF;
 result:=fulfillment.registered_vehicle_json(v,false);
 INSERT INTO fulfillment.vehicle_registry_commands(actor_id,request_id,command,result) VALUES(actor,request_id,intent,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.update_registered_vehicle(subject uuid, request_id uuid, vehicle_id bigint, expected_revision bigint, vehicle_type text, plate text, model text, color text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.update_registered_vehicle(subject uuid, request_id uuid, vehicle_id bigint, expected_revision bigint, vehicle_type text, plate text, model text, color text) TO scope_runtime;
