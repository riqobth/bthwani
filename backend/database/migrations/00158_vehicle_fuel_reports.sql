-- +goose Up
CREATE TABLE fulfillment.vehicle_fuel_reports (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 request_id uuid NOT NULL UNIQUE,
 operator_person_id bigint NOT NULL REFERENCES identity.people(id),
 captain_person_id bigint NOT NULL REFERENCES fulfillment.captain_vehicles(captain_person_id),
 vehicle_revision bigint NOT NULL CHECK(vehicle_revision>0),
 vehicle_type text NOT NULL CHECK(vehicle_type IN ('bicycle','motorcycle','car','van')),
 plate_number text NOT NULL,
 make_model text NOT NULL,
 fuel_type text NOT NULL CHECK(fuel_type IN ('petrol','diesel','other')),
 volume_ml bigint NOT NULL CHECK(volume_ml BETWEEN 1 AND 1000000000),
 odometer_km bigint NOT NULL CHECK(odometer_km BETWEEN 0 AND 10000000),
 fueled_on date NOT NULL,
 reference text NOT NULL CHECK(char_length(reference) BETWEEN 1 AND 120 AND reference=btrim(reference) AND reference !~ '[[:cntrl:]]'),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
REVOKE ALL ON fulfillment.vehicle_fuel_reports FROM PUBLIC,scope_runtime;
REVOKE ALL ON SEQUENCE fulfillment.vehicle_fuel_reports_id_seq FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.fuel_report_json(r fulfillment.vehicle_fuel_reports) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',r.id,'requestId',r.request_id,'operatorPersonId',r.operator_person_id,
 'captainPersonId',r.captain_person_id,'vehicleRevision',r.vehicle_revision,'vehicleType',r.vehicle_type,
 'plateNumber',r.plate_number,'makeModel',r.make_model,'fuelType',r.fuel_type,'volumeMl',r.volume_ml,
 'odometerKm',r.odometer_km,'fueledOn',to_char(r.fueled_on,'YYYY-MM-DD'),'reference',r.reference,'recordedAt',r.recorded_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.fuel_report_json(fulfillment.vehicle_fuel_reports) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.record_vehicle_fuel(subject uuid,request_key uuid,captain bigint,expected_revision bigint,
 fuel text,volume bigint,odometer bigint,filled date,source text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; v fulfillment.captain_vehicles%ROWTYPE; r fulfillment.vehicle_fuel_reports%ROWTYPE;
 ref text:=btrim(coalesce(source,''));
BEGIN
 actor:=fulfillment.maintenance_operator(subject);
 IF actor IS NULL THEN RETURN NULL; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR captain IS NULL OR captain<1 OR
 expected_revision IS NULL OR expected_revision<1 OR fuel IS NULL OR fuel NOT IN ('petrol','diesel','other') OR
 volume IS NULL OR volume NOT BETWEEN 1 AND 1000000000 OR odometer IS NULL OR odometer NOT BETWEEN 0 AND 10000000 OR
 filled IS NULL OR filled<DATE '1900-01-01' OR filled>timezone('Asia/Aden',clock_timestamp())::date OR
 char_length(ref) NOT BETWEEN 1 AND 120 OR ref ~ '[[:cntrl:]]'
 THEN RAISE EXCEPTION 'invalid fuel report' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.fuel:'||request_key::text,0));
 SELECT * INTO r FROM fulfillment.vehicle_fuel_reports WHERE request_id=request_key;
 IF FOUND THEN
  IF (r.operator_person_id,r.captain_person_id,r.vehicle_revision,r.fuel_type,r.volume_ml,r.odometer_km,r.fueled_on,r.reference)
   IS DISTINCT FROM (actor,captain,expected_revision,fuel,volume,odometer,filled,ref)
  THEN RAISE EXCEPTION 'fuel request conflict' USING ERRCODE='40001'; END IF;
  RETURN fulfillment.fuel_report_json(r);
 END IF;
 SELECT * INTO v FROM fulfillment.captain_vehicles WHERE captain_person_id=captain FOR SHARE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF v.revision<>expected_revision THEN RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE='40001'; END IF;
 INSERT INTO fulfillment.vehicle_fuel_reports(request_id,operator_person_id,captain_person_id,vehicle_revision,
 vehicle_type,plate_number,make_model,fuel_type,volume_ml,odometer_km,fueled_on,reference)
 VALUES(request_key,actor,captain,v.revision,v.vehicle_type,v.plate_number,v.make_model,fuel,volume,odometer,filled,ref)
 RETURNING * INTO r;
 RETURN fulfillment.fuel_report_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.record_vehicle_fuel(uuid,uuid,bigint,bigint,text,bigint,bigint,date,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.record_vehicle_fuel(uuid,uuid,bigint,bigint,text,bigint,bigint,date,text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_fuel_page(subject uuid,before_id bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF fulfillment.maintenance_operator(subject) IS NULL THEN RETURN NULL; END IF;
 IF before_id IS NOT NULL AND NOT EXISTS(SELECT FROM fulfillment.vehicle_fuel_reports WHERE id=before_id)
 THEN RETURN '404'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(fulfillment.fuel_report_json(r::fulfillment.vehicle_fuel_reports) ORDER BY r.id DESC)
 FROM (SELECT * FROM fulfillment.vehicle_fuel_reports WHERE before_id IS NULL OR id<before_id ORDER BY id DESC LIMIT 100) r),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.vehicle_fuel_page(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.vehicle_fuel_page(uuid,bigint) TO scope_runtime;
-- +goose Down
-- Preserve fuel evidence through forward recovery.
