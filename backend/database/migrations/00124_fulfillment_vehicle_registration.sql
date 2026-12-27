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
CREATE FUNCTION fulfillment.sync_legacy_vehicle_registry() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    v fulfillment.registered_vehicles;
    changed_identity boolean;
BEGIN
    PERFORM pg_advisory_xact_lock(81312,1);
    IF TG_OP='INSERT' THEN
        INSERT INTO fulfillment.registered_vehicles
          (captain_person_id,vehicle_type,plate_number,make_model,color,legacy_captain_id,legacy_revision)
        VALUES (NEW.captain_person_id,NEW.vehicle_type,NEW.plate_number,NEW.make_model,NEW.color,NEW.captain_person_id,NEW.revision);
        RETURN NEW;
    END IF;
    SELECT * INTO v FROM fulfillment.registered_vehicles WHERE legacy_captain_id=NEW.captain_person_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'missing legacy vehicle registry' USING ERRCODE='40001'; END IF;
    changed_identity := (v.vehicle_type,v.plate_number,v.make_model)
        IS DISTINCT FROM (NEW.vehicle_type,NEW.plate_number,NEW.make_model);
    IF changed_identity OR v.color IS DISTINCT FROM NEW.color THEN
        UPDATE fulfillment.registered_vehicles SET
          vehicle_type=NEW.vehicle_type,plate_number=NEW.plate_number,make_model=NEW.make_model,color=NEW.color,
          identity_revision=identity_revision+CASE WHEN changed_identity THEN 1 ELSE 0 END,
          verification_state=CASE WHEN changed_identity THEN 'pending' ELSE verification_state END,
          review_note=CASE WHEN changed_identity THEN NULL ELSE review_note END,
          canonical_vehicle_id=CASE WHEN changed_identity THEN NULL ELSE canonical_vehicle_id END,
          revision=revision+1,legacy_revision=NEW.revision,updated_at=clock_timestamp()
        WHERE id=v.id;
        IF changed_identity THEN
            UPDATE fulfillment.vehicle_registry_selections SET vehicle_id=NULL,revision=revision+1,updated_at=clock_timestamp()
            WHERE vehicle_id=v.id;
        END IF;
    ELSE
        UPDATE fulfillment.registered_vehicles SET legacy_revision=NEW.revision WHERE id=v.id;
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.sync_legacy_vehicle_registry() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.update_registered_vehicle(subject uuid, request_id uuid, vehicle_id bigint, expected_revision bigint, vehicle_type text, plate text, model text, color text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; intent jsonb; result jsonb; v fulfillment.registered_vehicles; legacy_id bigint; changed_identity boolean;
BEGIN
 actor:=fulfillment.vehicle_registry_captain(subject,true);
 IF actor IS NULL THEN RETURN NULL; END IF;
 IF vehicle_id IS NULL OR vehicle_id NOT BETWEEN 1 AND 9007199254740991 OR expected_revision IS NULL OR expected_revision<1
 OR NOT fulfillment.vehicle_registry_fields_valid(vehicle_type,plate,model,color) THEN
    RAISE EXCEPTION 'invalid vehicle update' USING ERRCODE='22023';
 END IF;
 intent:=jsonb_build_array('update',vehicle_id,expected_revision,vehicle_type,plate,model,color);
 -- Imported vehicles are synchronized by the legacy trigger. Lock that row
 -- before the registry lock, matching all existing writers.
 SELECT legacy_captain_id INTO legacy_id FROM fulfillment.registered_vehicles
 WHERE id=vehicle_id AND captain_person_id=actor;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF legacy_id IS NOT NULL THEN
    PERFORM 1 FROM fulfillment.captain_vehicles WHERE captain_person_id=legacy_id FOR UPDATE;
 END IF;
 PERFORM pg_advisory_xact_lock(81312,1);
 result:=fulfillment.vehicle_registry_replay(actor,request_id,intent);
 IF result IS NOT NULL THEN RETURN result; END IF;
 SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id=vehicle_id AND captain_person_id=actor FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF v.revision<>expected_revision THEN RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE='40001'; END IF;
 changed_identity:=(v.vehicle_type,v.plate_number,v.make_model) IS DISTINCT FROM (vehicle_type,plate,model);
 IF legacy_id IS NOT NULL AND (changed_identity OR v.color IS DISTINCT FROM color) THEN
    UPDATE fulfillment.captain_vehicles old SET
      vehicle_type=update_registered_vehicle.vehicle_type,plate_number=plate,make_model=model,color=update_registered_vehicle.color,
      verification_state=CASE WHEN changed_identity THEN 'pending' ELSE old.verification_state END,
      review_note=CASE WHEN changed_identity THEN '' ELSE old.review_note END,
      revision=old.revision+1,updated_at=clock_timestamp()
    WHERE old.captain_person_id=legacy_id;
    SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id=vehicle_id;
 ELSE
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
 END IF;
 result:=fulfillment.registered_vehicle_json(v,false);
 INSERT INTO fulfillment.vehicle_registry_commands(actor_id,request_id,command,result) VALUES(actor,request_id,intent,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.update_registered_vehicle(subject uuid, request_id uuid, vehicle_id bigint, expected_revision bigint, vehicle_type text, plate text, model text, color text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.update_registered_vehicle(subject uuid, request_id uuid, vehicle_id bigint, expected_revision bigint, vehicle_type text, plate text, model text, color text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.upsert_captain_vehicle(subject uuid, v_type text, v_plate text, v_model text, v_color text, expected_revision bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    existing fulfillment.captain_vehicles;
    norm_plate text := btrim(coalesce(v_plate, ''));
    norm_model text := btrim(coalesce(v_model, ''));
    norm_color text := btrim(coalesce(v_color, ''));
    row_out fulfillment.captain_vehicles;
BEGIN
    SELECT c.person_id INTO cap_id
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject;
    IF cap_id IS NULL THEN
        RETURN NULL;
    END IF;
    IF v_type IS NULL OR v_type NOT IN ('bicycle', 'motorcycle', 'car', 'van') THEN
        RAISE EXCEPTION 'invalid vehicle type' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_plate) NOT BETWEEN 1 AND 32 OR norm_plate ~ '[[:cntrl:]]'
       OR char_length(norm_model) NOT BETWEEN 1 AND 80 OR norm_model ~ '[[:cntrl:]]'
       OR char_length(norm_color) NOT BETWEEN 1 AND 40 OR norm_color ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid vehicle fields' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO existing FROM fulfillment.captain_vehicles WHERE captain_person_id = cap_id FOR UPDATE;
    IF NOT FOUND THEN
        IF expected_revision IS NULL OR expected_revision <> 0 THEN
            RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE = '40001';
        END IF;
        INSERT INTO fulfillment.captain_vehicles (captain_person_id, vehicle_type, plate_number, make_model, color)
        VALUES (cap_id, v_type, norm_plate, norm_model, norm_color)
        RETURNING * INTO row_out;
        RETURN fulfillment.vehicle_json(row_out);
    END IF;
    IF expected_revision IS NULL OR existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE = '40001';
    END IF;
    UPDATE fulfillment.captain_vehicles
    SET vehicle_type = v_type,
        plate_number = norm_plate,
        make_model = norm_model,
        color = norm_color,
        verification_state = 'pending',
        review_note = '',
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE captain_person_id = cap_id
    RETURNING * INTO row_out;
    RETURN fulfillment.vehicle_json(row_out);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.upsert_captain_vehicle(subject uuid, v_type text, v_plate text, v_model text, v_color text, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.upsert_captain_vehicle(subject uuid, v_type text, v_plate text, v_model text, v_color text, expected_revision bigint) TO scope_runtime;
