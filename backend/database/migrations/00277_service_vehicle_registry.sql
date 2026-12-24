-- +goose Up
-- A provisional registry. Its selections have no assignment authority until
-- the owning task lifecycles and vehicle-scoped safety decisions are integrated.
LOCK TABLE fulfillment.captain_vehicles IN SHARE ROW EXCLUSIVE MODE;

CREATE TABLE fulfillment.vehicle_identity_authorities (
    namespace text PRIMARY KEY CHECK (namespace ~ '^[a-z][a-z0-9_]{0,79}$'),
    label text NOT NULL CHECK (char_length(label) BETWEEN 1 AND 120 AND label !~ '[[:cntrl:]]'),
    active boolean NOT NULL DEFAULT true
);
CREATE TABLE fulfillment.vehicle_registry_reviewers (
    person_id bigint PRIMARY KEY REFERENCES identity.people(id),
    active boolean NOT NULL DEFAULT true
);
CREATE TABLE fulfillment.registered_vehicles (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    captain_person_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
    vehicle_type text NOT NULL CHECK (vehicle_type IN ('bicycle','motorcycle','car','van')),
    plate_number text NOT NULL CHECK (plate_number=btrim(plate_number) AND char_length(plate_number) BETWEEN 1 AND 32 AND plate_number !~ '[[:cntrl:]]'),
    make_model text NOT NULL CHECK (make_model=btrim(make_model) AND char_length(make_model) BETWEEN 1 AND 80 AND make_model !~ '[[:cntrl:]]'),
    color text NOT NULL CHECK (color=btrim(color) AND char_length(color) BETWEEN 1 AND 40 AND color !~ '[[:cntrl:]]'),
    revision bigint NOT NULL DEFAULT 1 CHECK (revision>0),
    identity_revision bigint NOT NULL DEFAULT 1 CHECK (identity_revision>0),
    verification_state text NOT NULL DEFAULT 'pending' CHECK (verification_state IN ('pending','verified','rejected','duplicate')),
    review_note text CHECK (review_note IS NULL OR (char_length(review_note) BETWEEN 1 AND 240 AND review_note !~ '[[:cntrl:]]')),
    identity_namespace text REFERENCES fulfillment.vehicle_identity_authorities(namespace),
    identity_reference text CHECK (identity_reference ~ '^[A-Z0-9]{1,160}$'),
    canonical_vehicle_id bigint REFERENCES fulfillment.registered_vehicles(id),
    legacy_captain_id bigint UNIQUE REFERENCES fulfillment.captain_vehicles(captain_person_id),
    legacy_revision bigint,
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    CHECK ((identity_namespace IS NULL) = (identity_reference IS NULL)),
    CHECK ((legacy_captain_id IS NULL) = (legacy_revision IS NULL)),
    CHECK (legacy_captain_id IS NULL OR legacy_captain_id=captain_person_id),
    CHECK ((verification_state='duplicate') = (canonical_vehicle_id IS NOT NULL)),
    CHECK (canonical_vehicle_id IS NULL OR canonical_vehicle_id<>id),
    CHECK (verification_state<>'verified' OR identity_reference IS NOT NULL)
);
CREATE UNIQUE INDEX registered_vehicle_identity ON fulfillment.registered_vehicles(identity_namespace,identity_reference)
    WHERE identity_reference IS NOT NULL;
CREATE INDEX registered_vehicles_captain ON fulfillment.registered_vehicles(captain_person_id,id DESC);

CREATE TABLE fulfillment.vehicle_registry_selections (
    captain_person_id bigint PRIMARY KEY REFERENCES fulfillment.captains(person_id),
    vehicle_id bigint REFERENCES fulfillment.registered_vehicles(id),
    revision bigint NOT NULL CHECK (revision>0),
    updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE fulfillment.vehicle_registry_history (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    vehicle_id bigint NOT NULL REFERENCES fulfillment.registered_vehicles(id),
    revision bigint NOT NULL,
    snapshot jsonb NOT NULL,
    recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE(vehicle_id,revision)
);
CREATE TABLE fulfillment.vehicle_registry_commands (
    actor_id bigint NOT NULL REFERENCES identity.people(id),
    request_id uuid NOT NULL CHECK (request_id<>'00000000-0000-0000-0000-000000000000'::uuid),
    command jsonb NOT NULL,
    result jsonb NOT NULL,
    recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (actor_id,request_id)
);

-- Existing rows are provisional. Current plates, documents and historical holds
-- cannot establish a permanent physical identity.
INSERT INTO fulfillment.registered_vehicles
    (captain_person_id,vehicle_type,plate_number,make_model,color,legacy_captain_id,legacy_revision)
SELECT captain_person_id,vehicle_type,plate_number,make_model,color,captain_person_id,revision
FROM fulfillment.captain_vehicles ORDER BY captain_person_id;
INSERT INTO fulfillment.vehicle_registry_history(vehicle_id,revision,snapshot)
SELECT id,revision,to_jsonb(v) FROM fulfillment.registered_vehicles v;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_registry_snapshot()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
    IF TG_OP='UPDATE' AND NEW.revision=OLD.revision THEN RETURN NEW; END IF;
    INSERT INTO fulfillment.vehicle_registry_history(vehicle_id,revision,snapshot)
    VALUES (NEW.id,NEW.revision,to_jsonb(NEW));
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
CREATE TRIGGER vehicle_registry_snapshot AFTER INSERT OR UPDATE ON fulfillment.registered_vehicles
FOR EACH ROW EXECUTE FUNCTION fulfillment.vehicle_registry_snapshot();

-- Every legacy vehicle writer already owns its legacy row lock before this
-- trigger takes the registry lock. New commands that modify an imported
-- vehicle follow the same order. No registry writer locks a task or hold.
-- +goose StatementBegin
CREATE FUNCTION fulfillment.sync_legacy_vehicle_registry()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
CREATE TRIGGER sync_legacy_vehicle_registry AFTER INSERT OR UPDATE ON fulfillment.captain_vehicles
FOR EACH ROW EXECUTE FUNCTION fulfillment.sync_legacy_vehicle_registry();

-- +goose StatementBegin
CREATE FUNCTION fulfillment.registered_vehicle_json(v fulfillment.registered_vehicles, operator_view boolean)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object(
    'id',v.id,'captainPersonId',v.captain_person_id,'revision',v.revision,'identityRevision',v.identity_revision,
    'vehicleType',v.vehicle_type,'plateNumber',v.plate_number,'makeModel',v.make_model,'color',v.color,
    'verificationState',v.verification_state,'reviewNote',v.review_note,
    'canonicalVehicleId',CASE WHEN operator_view THEN v.canonical_vehicle_id ELSE NULL END,
    'createdAt',v.created_at,'updatedAt',v.updated_at
 );
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_registry_captain(subject uuid, write_access boolean)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint;
BEGIN
 SELECT c.person_id INTO actor FROM identity.identity_links l
 JOIN fulfillment.captains c ON c.person_id=l.person_id
 WHERE l.provider_subject=subject AND (NOT write_access OR c.active) FOR SHARE OF l,c;
 RETURN actor;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_registry_reviewer(subject uuid)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint;
BEGIN
 SELECT o.person_id INTO actor FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
 JOIN fulfillment.vehicle_registry_reviewers r ON r.person_id=o.person_id AND r.active
 WHERE l.provider_subject=subject FOR SHARE OF l,o,r;
 RETURN actor;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_registry_replay(actor bigint, key uuid, intent jsonb)
RETURNS jsonb LANGUAGE plpgsql SET search_path=pg_catalog AS $$
DECLARE prior fulfillment.vehicle_registry_commands;
BEGIN
 IF key IS NULL OR key='00000000-0000-0000-0000-000000000000'::uuid THEN
    RAISE EXCEPTION 'invalid request identity' USING ERRCODE='22023';
 END IF;
 SELECT * INTO prior FROM fulfillment.vehicle_registry_commands WHERE actor_id=actor AND request_id=key;
 IF FOUND THEN
    IF prior.command<>intent THEN RAISE EXCEPTION 'request identity conflict' USING ERRCODE='40001'; END IF;
    RETURN prior.result;
 END IF;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_registry_fields_valid(t text,p text,m text,c text)
RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $$
 SELECT coalesce(t IN ('bicycle','motorcycle','car','van')
   AND p=btrim(p) AND char_length(p) BETWEEN 1 AND 32 AND p !~ '[[:cntrl:]]'
   AND m=btrim(m) AND char_length(m) BETWEEN 1 AND 80 AND m !~ '[[:cntrl:]]'
   AND c=btrim(c) AND char_length(c) BETWEEN 1 AND 40 AND c !~ '[[:cntrl:]]',false);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_registered_vehicles(subject uuid,before_id bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_vehicle_registry_reviews(subject uuid,before_id bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 IF before_id IS NOT NULL AND before_id NOT BETWEEN 1 AND 9007199254740991 THEN
    RAISE EXCEPTION 'invalid cursor' USING ERRCODE='22023';
 END IF;
 actor:=fulfillment.vehicle_registry_reviewer(subject);
 IF actor IS NULL THEN RAISE EXCEPTION 'vehicle registry review permission required' USING ERRCODE='42501'; END IF;
 PERFORM pg_advisory_xact_lock_shared(81312,1);
 WITH page AS MATERIALIZED (
    SELECT v AS vehicle,v.id FROM fulfillment.registered_vehicles v
    WHERE before_id IS NULL OR v.id<before_id ORDER BY v.id DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((
    SELECT jsonb_agg(fulfillment.registered_vehicle_json(p.vehicle,true) ORDER BY p.id DESC)
    FROM (SELECT * FROM page ORDER BY id DESC LIMIT 50) p
 ),'[]'::jsonb),'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_vehicle_identity_authorities(subject uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 actor:=fulfillment.vehicle_registry_reviewer(subject);
 IF actor IS NULL THEN RAISE EXCEPTION 'vehicle registry review permission required' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('namespace',namespace,'label',label) ORDER BY namespace),'[]'::jsonb)
 INTO result FROM fulfillment.vehicle_identity_authorities WHERE active;
 RETURN result;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION fulfillment.register_vehicle(subject uuid,request_id uuid,vehicle_type text,plate text,model text,color text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
-- +goose StatementBegin
CREATE FUNCTION fulfillment.update_registered_vehicle(subject uuid,request_id uuid,vehicle_id bigint,expected_revision bigint,
 vehicle_type text,plate text,model text,color text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
-- +goose StatementBegin
CREATE FUNCTION fulfillment.select_registered_vehicle(subject uuid,request_id uuid,vehicle_id bigint,expected_selection_revision bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; intent jsonb; result jsonb; v fulfillment.registered_vehicles; current_revision bigint;
BEGIN
 actor:=fulfillment.vehicle_registry_captain(subject,true);
 IF actor IS NULL THEN RETURN NULL; END IF;
 IF vehicle_id IS NULL OR vehicle_id NOT BETWEEN 1 AND 9007199254740991
 OR expected_selection_revision IS NULL OR expected_selection_revision NOT BETWEEN 0 AND 9007199254740991 THEN
    RAISE EXCEPTION 'invalid vehicle selection' USING ERRCODE='22023';
 END IF;
 intent:=jsonb_build_array('select',vehicle_id,expected_selection_revision);
 PERFORM pg_advisory_xact_lock(81312,1);
 result:=fulfillment.vehicle_registry_replay(actor,request_id,intent);
 IF result IS NOT NULL THEN RETURN result; END IF;
 SELECT * INTO v FROM fulfillment.registered_vehicles r WHERE r.id=select_registered_vehicle.vehicle_id AND r.captain_person_id=actor;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF v.verification_state<>'verified' THEN RAISE EXCEPTION 'vehicle identity not verified' USING ERRCODE='40001'; END IF;
 SELECT s.revision INTO current_revision FROM fulfillment.vehicle_registry_selections s WHERE s.captain_person_id=actor;
 current_revision:=coalesce(current_revision,0);
 IF current_revision<>expected_selection_revision THEN RAISE EXCEPTION 'selection revision conflict' USING ERRCODE='40001'; END IF;
 INSERT INTO fulfillment.vehicle_registry_selections(captain_person_id,vehicle_id,revision)
 VALUES(actor,vehicle_id,current_revision+1)
 ON CONFLICT(captain_person_id) DO UPDATE SET vehicle_id=EXCLUDED.vehicle_id,revision=EXCLUDED.revision,updated_at=clock_timestamp();
 result:=jsonb_build_object('vehicleId',vehicle_id,'revision',current_revision+1);
 INSERT INTO fulfillment.vehicle_registry_commands(actor_id,request_id,command,result) VALUES(actor,request_id,intent,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION fulfillment.review_registered_vehicle(subject uuid,request_id uuid,vehicle_id bigint,expected_revision bigint,
 decision text,note text,identity_namespace text,identity_reference text,canonical_vehicle_id bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; intent jsonb; result jsonb; v fulfillment.registered_vehicles; canonical fulfillment.registered_vehicles;
 norm_note text:=nullif(btrim(coalesce(note,'')),'');
BEGIN
 actor:=fulfillment.vehicle_registry_reviewer(subject);
 IF actor IS NULL THEN RAISE EXCEPTION 'vehicle registry review permission required' USING ERRCODE='42501'; END IF;
 IF vehicle_id IS NULL OR vehicle_id NOT BETWEEN 1 AND 9007199254740991 OR expected_revision IS NULL OR expected_revision<1
 OR decision IS NULL OR decision NOT IN ('verified','rejected','duplicate')
 OR char_length(norm_note)>240 OR norm_note ~ '[[:cntrl:]]'
 OR (decision IN ('rejected','duplicate') AND norm_note IS NULL) THEN
    RAISE EXCEPTION 'invalid vehicle review' USING ERRCODE='22023';
 END IF;
 IF decision='rejected' THEN
    IF identity_namespace IS NOT NULL OR identity_reference IS NOT NULL OR canonical_vehicle_id IS NOT NULL THEN
       RAISE EXCEPTION 'unexpected identity evidence' USING ERRCODE='22023';
    END IF;
 ELSE
    IF identity_namespace IS NULL OR identity_namespace !~ '^[a-z][a-z0-9_]{0,79}$'
       OR identity_reference IS NULL OR identity_reference !~ '^[A-Z0-9]{1,160}$'
       OR (decision='verified' AND canonical_vehicle_id IS NOT NULL)
       OR (decision='duplicate' AND (canonical_vehicle_id IS NULL OR canonical_vehicle_id NOT BETWEEN 1 AND 9007199254740991
                                     OR canonical_vehicle_id=vehicle_id)) THEN
       RAISE EXCEPTION 'invalid identity evidence' USING ERRCODE='22023';
    END IF;
 END IF;
 intent:=jsonb_build_array('review',vehicle_id,expected_revision,decision,note,identity_namespace,identity_reference,canonical_vehicle_id);
 PERFORM pg_advisory_xact_lock(81312,1);
 result:=fulfillment.vehicle_registry_replay(actor,request_id,intent);
 IF result IS NOT NULL THEN RETURN result; END IF;
 SELECT * INTO v FROM fulfillment.registered_vehicles r WHERE r.id=vehicle_id FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF v.revision<>expected_revision THEN RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE='40001'; END IF;
 IF decision<>'rejected' THEN
    PERFORM 1 FROM fulfillment.vehicle_identity_authorities a WHERE a.namespace=identity_namespace AND a.active FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'identity authority unavailable' USING ERRCODE='22023'; END IF;
    IF v.identity_reference IS NOT NULL AND
       (v.identity_namespace,v.identity_reference) IS DISTINCT FROM (identity_namespace,identity_reference) THEN
       RAISE EXCEPTION 'permanent vehicle identity conflict' USING ERRCODE='40001';
    END IF;
    IF decision='verified' THEN
       IF EXISTS(SELECT 1 FROM fulfillment.registered_vehicles r WHERE r.identity_namespace=review_registered_vehicle.identity_namespace
          AND r.identity_reference=review_registered_vehicle.identity_reference AND r.id<>vehicle_id) THEN
          RAISE EXCEPTION 'vehicle identity already registered' USING ERRCODE='40001';
       END IF;
    ELSE
       IF v.identity_reference IS NOT NULL THEN
          RAISE EXCEPTION 'permanent vehicle identity conflict' USING ERRCODE='40001';
       END IF;
       SELECT * INTO canonical FROM fulfillment.registered_vehicles r WHERE r.id=review_registered_vehicle.canonical_vehicle_id
         AND r.identity_namespace=review_registered_vehicle.identity_namespace
         AND r.identity_reference=review_registered_vehicle.identity_reference;
       IF NOT FOUND THEN RAISE EXCEPTION 'canonical identity conflict' USING ERRCODE='40001'; END IF;
    END IF;
 END IF;
 UPDATE fulfillment.registered_vehicles r SET
    verification_state=decision,review_note=norm_note,
    identity_namespace=CASE WHEN decision='verified' THEN review_registered_vehicle.identity_namespace ELSE r.identity_namespace END,
    identity_reference=CASE WHEN decision='verified' THEN review_registered_vehicle.identity_reference ELSE r.identity_reference END,
    canonical_vehicle_id=CASE WHEN decision='duplicate' THEN review_registered_vehicle.canonical_vehicle_id ELSE NULL END,
    revision=r.revision+1,updated_at=clock_timestamp()
 WHERE r.id=vehicle_id RETURNING * INTO v;
 IF decision<>'verified' THEN
    UPDATE fulfillment.vehicle_registry_selections s SET vehicle_id=NULL,revision=s.revision+1,updated_at=clock_timestamp()
    WHERE s.vehicle_id=review_registered_vehicle.vehicle_id;
 END IF;
 result:=fulfillment.registered_vehicle_json(v,true);
 INSERT INTO fulfillment.vehicle_registry_commands(actor_id,request_id,command,result) VALUES(actor,request_id,intent,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd

REVOKE ALL ON TABLE fulfillment.vehicle_identity_authorities,fulfillment.vehicle_registry_reviewers,
 fulfillment.registered_vehicles,fulfillment.vehicle_registry_selections,fulfillment.vehicle_registry_history,
 fulfillment.vehicle_registry_commands FROM PUBLIC,scope_runtime;
REVOKE ALL ON SEQUENCE fulfillment.registered_vehicles_id_seq,fulfillment.vehicle_registry_history_id_seq FROM PUBLIC,scope_runtime;
REVOKE ALL ON FUNCTION fulfillment.vehicle_registry_snapshot(),fulfillment.sync_legacy_vehicle_registry(),
 fulfillment.registered_vehicle_json(fulfillment.registered_vehicles,boolean),fulfillment.vehicle_registry_captain(uuid,boolean),
 fulfillment.vehicle_registry_reviewer(uuid),fulfillment.vehicle_registry_replay(bigint,uuid,jsonb),
 fulfillment.vehicle_registry_fields_valid(text,text,text,text),fulfillment.list_registered_vehicles(uuid,bigint),
 fulfillment.list_vehicle_registry_reviews(uuid,bigint),fulfillment.list_vehicle_identity_authorities(uuid),
 fulfillment.register_vehicle(uuid,uuid,text,text,text,text),
 fulfillment.update_registered_vehicle(uuid,uuid,bigint,bigint,text,text,text,text),
 fulfillment.select_registered_vehicle(uuid,uuid,bigint,bigint),
 fulfillment.review_registered_vehicle(uuid,uuid,bigint,bigint,text,text,text,text,bigint) FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION fulfillment.list_registered_vehicles(uuid,bigint),
 fulfillment.list_vehicle_registry_reviews(uuid,bigint),fulfillment.list_vehicle_identity_authorities(uuid),
 fulfillment.register_vehicle(uuid,uuid,text,text,text,text),
 fulfillment.update_registered_vehicle(uuid,uuid,bigint,bigint,text,text,text,text),
 fulfillment.select_registered_vehicle(uuid,uuid,bigint,bigint),
 fulfillment.review_registered_vehicle(uuid,uuid,bigint,bigint,text,text,text,text,bigint) TO scope_runtime;

-- +goose Down
-- Forward recovery preserves identity claims, review history and command receipts.
