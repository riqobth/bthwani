-- +goose Up
CREATE TABLE fulfillment.vehicle_maintenance (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 request_id uuid NOT NULL UNIQUE,
 operator_person_id bigint NOT NULL REFERENCES identity.people(id),
 captain_person_id bigint NOT NULL REFERENCES fulfillment.captain_vehicles(captain_person_id),
 vehicle_revision bigint NOT NULL CHECK(vehicle_revision>0),
 vehicle_type text NOT NULL CHECK(vehicle_type IN ('bicycle','motorcycle','car','van')),
 plate_number text NOT NULL,
 make_model text NOT NULL,
 category text NOT NULL CHECK(category IN ('service','repair','tyres','other')),
 completed_on date NOT NULL,
 notes text NOT NULL CHECK(char_length(notes) BETWEEN 1 AND 500 AND notes=btrim(notes) AND notes !~ '[[:cntrl:]]'),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
REVOKE ALL ON fulfillment.vehicle_maintenance FROM PUBLIC,scope_runtime;
REVOKE ALL ON SEQUENCE fulfillment.vehicle_maintenance_id_seq FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.maintenance_operator(subject uuid) RETURNS bigint
LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT o.person_id FROM identity.identity_links l JOIN operators.operators o
 ON o.person_id=l.person_id AND o.state='active' WHERE l.provider_subject=subject FOR SHARE OF o,l;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.maintenance_operator(uuid) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.maintenance_json(m fulfillment.vehicle_maintenance) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',m.id,'requestId',m.request_id,'operatorPersonId',m.operator_person_id,
 'captainPersonId',m.captain_person_id,'vehicleRevision',m.vehicle_revision,'vehicleType',m.vehicle_type,
 'plateNumber',m.plate_number,'makeModel',m.make_model,'category',m.category,
 'completedOn',to_char(m.completed_on,'YYYY-MM-DD'),'notes',m.notes,'recordedAt',m.recorded_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.maintenance_json(fulfillment.vehicle_maintenance) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.record_vehicle_maintenance(subject uuid,request_key uuid,captain bigint,
 expected_revision bigint,kind text,completion date,description text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; v fulfillment.captain_vehicles%ROWTYPE; m fulfillment.vehicle_maintenance%ROWTYPE;
 note text:=btrim(coalesce(description,''));
BEGIN
 actor:=fulfillment.maintenance_operator(subject);
 IF actor IS NULL THEN RETURN NULL; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR
 captain IS NULL OR captain<1 OR expected_revision IS NULL OR expected_revision<1 OR
 kind IS NULL OR kind NOT IN ('service','repair','tyres','other') OR completion IS NULL OR
 completion>timezone('Asia/Aden',clock_timestamp())::date OR completion<DATE '1900-01-01' OR
 char_length(note) NOT BETWEEN 1 AND 500 OR note ~ '[[:cntrl:]]'
 THEN RAISE EXCEPTION 'invalid maintenance' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.maintenance:'||request_key::text,0));
 SELECT * INTO m FROM fulfillment.vehicle_maintenance WHERE request_id=request_key;
 IF FOUND THEN
  IF (m.operator_person_id,m.captain_person_id,m.vehicle_revision,m.category,m.completed_on,m.notes)
   IS DISTINCT FROM (actor,captain,expected_revision,kind,completion,note)
   THEN RAISE EXCEPTION 'maintenance request conflict' USING ERRCODE='40001'; END IF;
  RETURN fulfillment.maintenance_json(m);
 END IF;
 SELECT * INTO v FROM fulfillment.captain_vehicles WHERE captain_person_id=captain FOR SHARE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF v.revision<>expected_revision THEN RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE='40001'; END IF;
 INSERT INTO fulfillment.vehicle_maintenance(request_id,operator_person_id,captain_person_id,vehicle_revision,
 vehicle_type,plate_number,make_model,category,completed_on,notes)
 VALUES(request_key,actor,captain,v.revision,v.vehicle_type,v.plate_number,v.make_model,kind,completion,note)
 RETURNING * INTO m;
 RETURN fulfillment.maintenance_json(m);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.record_vehicle_maintenance(uuid,uuid,bigint,bigint,text,date,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.record_vehicle_maintenance(uuid,uuid,bigint,bigint,text,date,text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_maintenance_page(subject uuid,before_id bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF fulfillment.maintenance_operator(subject) IS NULL THEN RETURN NULL; END IF;
 IF before_id IS NOT NULL AND NOT EXISTS(SELECT FROM fulfillment.vehicle_maintenance WHERE id=before_id)
 THEN RETURN '404'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(fulfillment.maintenance_json(r::fulfillment.vehicle_maintenance) ORDER BY r.id DESC)
 FROM (SELECT * FROM fulfillment.vehicle_maintenance WHERE before_id IS NULL OR id<before_id ORDER BY id DESC LIMIT 100) r),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.vehicle_maintenance_page(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.vehicle_maintenance_page(uuid,bigint) TO scope_runtime;
-- +goose Down
-- Preserve maintenance evidence through forward recovery.
