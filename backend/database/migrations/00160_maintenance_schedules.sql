-- +goose Up
CREATE TABLE fulfillment.maintenance_schedules (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 captain_person_id bigint NOT NULL REFERENCES fulfillment.captain_vehicles(captain_person_id),
 vehicle_revision bigint NOT NULL CHECK(vehicle_revision>0),
 vehicle_type text NOT NULL, plate_number text NOT NULL, make_model text NOT NULL,
 category text NOT NULL CHECK(category IN ('service','repair','tyres','other')),
 interval_days integer NOT NULL CHECK(interval_days BETWEEN 1 AND 3650),
 next_due date NOT NULL, active boolean NOT NULL DEFAULT true,
 revision bigint NOT NULL DEFAULT 1 CHECK(revision>0),
 last_maintenance_id bigint REFERENCES fulfillment.vehicle_maintenance(id),
 UNIQUE(captain_person_id,vehicle_revision,category)
);
CREATE TABLE fulfillment.maintenance_schedule_commands (
 request_id uuid PRIMARY KEY, actor_id bigint NOT NULL REFERENCES identity.people(id),
 input jsonb NOT NULL, result jsonb NOT NULL,
 maintenance_id bigint UNIQUE REFERENCES fulfillment.vehicle_maintenance(id),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
REVOKE ALL ON fulfillment.maintenance_schedules,fulfillment.maintenance_schedule_commands FROM PUBLIC,scope_runtime;
REVOKE ALL ON SEQUENCE fulfillment.maintenance_schedules_id_seq FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.schedule_json(s fulfillment.maintenance_schedules) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',s.id,'captainPersonId',s.captain_person_id,'vehicleRevision',s.vehicle_revision,
 'vehicleType',s.vehicle_type,'plateNumber',s.plate_number,'makeModel',s.make_model,'category',s.category,
 'intervalDays',s.interval_days,'nextDue',to_char(s.next_due,'YYYY-MM-DD'),'active',s.active,'revision',s.revision)
 || CASE WHEN s.last_maintenance_id IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('lastMaintenanceId',s.last_maintenance_id) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.schedule_json(fulfillment.maintenance_schedules) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.maintenance_schedule_command(subject uuid,request_key uuid,action text,
 captain bigint,vehicle_rev bigint,kind text,days integer,due date,schedule_id bigint,expected bigint,maintenance bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; s fulfillment.maintenance_schedules%ROWTYPE; v fulfillment.captain_vehicles%ROWTYPE;
 m fulfillment.vehicle_maintenance%ROWTYPE; old fulfillment.maintenance_schedule_commands%ROWTYPE;
 intent jsonb; result jsonb;
BEGIN
 actor:=fulfillment.maintenance_operator(subject);
 IF actor IS NULL THEN RETURN NULL; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR
  action IS NULL OR action NOT IN ('create','pause','resume','complete') THEN RETURN '400'::jsonb; END IF;
 intent:=jsonb_build_object('action',action,'captain',captain,'vehicleRevision',vehicle_rev,'category',kind,
  'days',days,'due',due,'scheduleId',schedule_id,'revision',expected,'maintenanceId',maintenance);
 PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.schedule:'||request_key::text,0));
 SELECT * INTO old FROM fulfillment.maintenance_schedule_commands WHERE request_id=request_key;
 IF FOUND THEN
  IF old.actor_id<>actor OR old.input<>intent THEN RETURN '409'::jsonb; END IF;
  RETURN old.result;
 END IF;
 IF action='create' THEN
  IF captain IS NULL OR captain<1 OR vehicle_rev IS NULL OR vehicle_rev<1 OR kind IS NULL OR
   kind NOT IN ('service','repair','tyres','other') OR days IS NULL OR days NOT BETWEEN 1 AND 3650 OR
   due IS NULL OR due NOT BETWEEN DATE '1900-01-01' AND DATE '2090-12-31' OR
   schedule_id IS NOT NULL OR expected IS NOT NULL OR maintenance IS NOT NULL THEN RETURN '400'::jsonb; END IF;
  SELECT * INTO v FROM fulfillment.captain_vehicles WHERE captain_person_id=captain FOR SHARE;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF v.revision<>vehicle_rev THEN RETURN '409'::jsonb; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.schedule.vehicle:'||captain::text,0));
  IF EXISTS(SELECT FROM fulfillment.maintenance_schedules WHERE captain_person_id=captain AND vehicle_revision=vehicle_rev AND category=kind)
   THEN RETURN '409'::jsonb; END IF;
  INSERT INTO fulfillment.maintenance_schedules(captain_person_id,vehicle_revision,vehicle_type,plate_number,make_model,category,interval_days,next_due)
   VALUES(captain,v.revision,v.vehicle_type,v.plate_number,v.make_model,kind,days,due) RETURNING * INTO s;
 ELSE
  IF captain IS NOT NULL OR vehicle_rev IS NOT NULL OR kind IS NOT NULL OR days IS NOT NULL OR due IS NOT NULL OR
   schedule_id IS NULL OR schedule_id<1 OR expected IS NULL OR expected<1 OR
   (action='complete' AND (maintenance IS NULL OR maintenance<1)) OR
   (action<>'complete' AND maintenance IS NOT NULL) THEN RETURN '400'::jsonb; END IF;
  SELECT * INTO s FROM fulfillment.maintenance_schedules WHERE id=schedule_id FOR UPDATE;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF s.revision<>expected THEN RETURN '409'::jsonb; END IF;
  IF action='pause' THEN
   IF NOT s.active THEN RETURN '409'::jsonb; END IF;
   UPDATE fulfillment.maintenance_schedules SET active=false,revision=revision+1 WHERE id=s.id RETURNING * INTO s;
  ELSE
   SELECT * INTO v FROM fulfillment.captain_vehicles WHERE captain_person_id=s.captain_person_id FOR SHARE;
   IF NOT FOUND OR v.revision<>s.vehicle_revision THEN RETURN '409'::jsonb; END IF;
   IF action='resume' THEN
    IF s.active THEN RETURN '409'::jsonb; END IF;
    UPDATE fulfillment.maintenance_schedules SET active=true,revision=revision+1 WHERE id=s.id RETURNING * INTO s;
   ELSE
    IF NOT s.active THEN RETURN '409'::jsonb; END IF;
    SELECT * INTO m FROM fulfillment.vehicle_maintenance WHERE id=maintenance;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF (m.captain_person_id,m.vehicle_revision,m.category) IS DISTINCT FROM (s.captain_person_id,s.vehicle_revision,s.category) OR
     m.completed_on<s.next_due-s.interval_days OR m.completed_on>DATE '2090-12-31' OR
     EXISTS(SELECT FROM fulfillment.maintenance_schedule_commands WHERE maintenance_id=maintenance)
     THEN RETURN '409'::jsonb; END IF;
    IF s.last_maintenance_id IS NOT NULL AND EXISTS(SELECT FROM fulfillment.vehicle_maintenance
      WHERE id=s.last_maintenance_id AND completed_on>=m.completed_on) THEN RETURN '409'::jsonb; END IF;
    UPDATE fulfillment.maintenance_schedules SET next_due=m.completed_on+s.interval_days,last_maintenance_id=m.id,
     revision=revision+1 WHERE id=s.id RETURNING * INTO s;
   END IF;
  END IF;
 END IF;
 result:=fulfillment.schedule_json(s);
 INSERT INTO fulfillment.maintenance_schedule_commands(request_id,actor_id,input,result,maintenance_id)
  VALUES(request_key,actor,intent,result,CASE WHEN action='complete' THEN maintenance ELSE NULL END);
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.maintenance_schedule_command(uuid,uuid,text,bigint,bigint,text,integer,date,bigint,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.maintenance_schedule_command(uuid,uuid,text,bigint,bigint,text,integer,date,bigint,bigint,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.maintenance_schedule_page(subject uuid,before_id bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF fulfillment.maintenance_operator(subject) IS NULL THEN RETURN NULL; END IF;
 IF before_id IS NOT NULL AND NOT EXISTS(SELECT FROM fulfillment.maintenance_schedules WHERE id=before_id) THEN RETURN '404'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(fulfillment.schedule_json(r::fulfillment.maintenance_schedules) ORDER BY r.id DESC)
 FROM (SELECT * FROM fulfillment.maintenance_schedules WHERE before_id IS NULL OR id<before_id ORDER BY id DESC LIMIT 100) r),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.maintenance_schedule_page(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.maintenance_schedule_page(uuid,bigint) TO scope_runtime;
-- +goose Down
-- Preserve schedule and maintenance evidence through forward recovery.
