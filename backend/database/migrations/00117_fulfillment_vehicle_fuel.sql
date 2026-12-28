-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.maintenance_operator(subject uuid) RETURNS bigint
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT o.person_id
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    LIMIT 1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.maintenance_operator(subject uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.fuel_report_json(r fulfillment.vehicle_fuel_reports) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',r.id,'requestId',r.request_id,'operatorPersonId',r.operator_person_id,
 'captainPersonId',r.captain_person_id,'vehicleId',r.vehicle_id,'vehicleRevision',r.vehicle_revision,'vehicleType',r.vehicle_type,
 'plateNumber',r.plate_number,'makeModel',r.make_model,'fuelType',r.fuel_type,'volumeMl',r.volume_ml,
 'odometerKm',r.odometer_km,'fueledOn',to_char(r.fueled_on,'YYYY-MM-DD'),'reference',r.reference,'recordedAt',r.recorded_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.fuel_report_json(r fulfillment.vehicle_fuel_reports) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.record_vehicle_fuel(subject uuid, request_key uuid, captain bigint, p_vehicle_id bigint, expected_revision bigint, fuel text, volume bigint, odometer bigint, filled date, source text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; v fulfillment.registered_vehicles%ROWTYPE; r fulfillment.vehicle_fuel_reports%ROWTYPE;
 ref text:=btrim(coalesce(source,''));
BEGIN
 actor:=fulfillment.maintenance_operator(subject);
 IF actor IS NULL THEN RETURN NULL; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR captain IS NULL OR captain<1 OR
 p_vehicle_id IS NULL OR p_vehicle_id<1 OR
 expected_revision IS NULL OR expected_revision<1 OR fuel IS NULL OR fuel NOT IN ('petrol','diesel','other') OR
 volume IS NULL OR volume NOT BETWEEN 1 AND 1000000000 OR odometer IS NULL OR odometer NOT BETWEEN 0 AND 10000000 OR
 filled IS NULL OR filled<DATE '1900-01-01' OR filled>timezone('Asia/Aden',clock_timestamp())::date OR
 char_length(ref) NOT BETWEEN 1 AND 120 OR ref ~ '[[:cntrl:]]'
 THEN RAISE EXCEPTION 'invalid fuel report' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.fuel:'||request_key::text,0));
 SELECT * INTO r FROM fulfillment.vehicle_fuel_reports WHERE request_id=request_key;
 IF FOUND THEN
  IF (r.operator_person_id,r.captain_person_id,r.vehicle_id,r.vehicle_revision,r.fuel_type,r.volume_ml,r.odometer_km,r.fueled_on,r.reference)
   IS DISTINCT FROM (actor,captain,p_vehicle_id,expected_revision,fuel,volume,odometer,filled,ref)
  THEN RAISE EXCEPTION 'fuel request conflict' USING ERRCODE='40001'; END IF;
  RETURN fulfillment.fuel_report_json(r);
 END IF;
 SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id=p_vehicle_id AND captain_person_id=captain FOR SHARE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF v.revision<>expected_revision THEN RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE='40001'; END IF;
 INSERT INTO fulfillment.vehicle_fuel_reports(request_id,operator_person_id,captain_person_id,vehicle_id,vehicle_revision,
 vehicle_type,plate_number,make_model,fuel_type,volume_ml,odometer_km,fueled_on,reference)
 VALUES(request_key,actor,captain,v.id,v.revision,v.vehicle_type,v.plate_number,v.make_model,fuel,volume,odometer,filled,ref)
 RETURNING * INTO r;
 RETURN fulfillment.fuel_report_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.record_vehicle_fuel(subject uuid, request_key uuid, captain bigint, p_vehicle_id bigint, expected_revision bigint, fuel text, volume bigint, odometer bigint, filled date, source text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.record_vehicle_fuel(subject uuid, request_key uuid, captain bigint, p_vehicle_id bigint, expected_revision bigint, fuel text, volume bigint, odometer bigint, filled date, source text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_fuel_page(subject uuid, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF fulfillment.maintenance_operator(subject) IS NULL THEN RETURN NULL; END IF;
 IF before_id IS NOT NULL AND NOT EXISTS(SELECT FROM fulfillment.vehicle_fuel_reports WHERE id=before_id)
 THEN RETURN '404'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(fulfillment.fuel_report_json(r::fulfillment.vehicle_fuel_reports) ORDER BY r.id DESC)
 FROM (SELECT * FROM fulfillment.vehicle_fuel_reports WHERE before_id IS NULL OR id<before_id ORDER BY id DESC LIMIT 100) r),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.vehicle_fuel_page(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.vehicle_fuel_page(subject uuid, before_id bigint) TO scope_runtime;
