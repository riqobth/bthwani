-- +goose Up
CREATE TABLE mobility.ride_destination_changes (
 id uuid PRIMARY KEY,
 ride_id bigint NOT NULL REFERENCES mobility.rides(id),
 passenger_id bigint NOT NULL REFERENCES identity.people(id),
 captain_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
 base_revision bigint NOT NULL CHECK (base_revision>0),
 original_terms jsonb NOT NULL,
 area_id bigint NOT NULL REFERENCES geography.service_areas(id),
 address text NOT NULL CHECK (char_length(address) BETWEEN 1 AND 240 AND address=btrim(address) AND address !~ '[[:cntrl:]]'),
 access_note text CHECK (access_note IS NULL OR (char_length(access_note) BETWEEN 1 AND 160 AND access_note=btrim(access_note) AND access_note !~ '[[:cntrl:]]')),
 latitude double precision NOT NULL CHECK (latitude BETWEEN -90 AND 90),
 longitude double precision NOT NULL CHECK (longitude BETWEEN -180 AND 180),
 state text NOT NULL CHECK (state IN ('requested','proposed','accepted','declined','support','expired')),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 expires_at timestamptz NOT NULL,
 proposal_key uuid,
 proposal_minor bigint CHECK (proposal_minor BETWEEN 1 AND 9007199254740991),
 ceiling_minor bigint NOT NULL CHECK (ceiling_minor>0),
 basis jsonb NOT NULL,
 decision_key uuid,
 applied_revision bigint,
 support_case_id bigint REFERENCES support.cases(id),
 CHECK ((proposal_key IS NULL AND proposal_minor IS NULL) OR
        (proposal_key IS NOT NULL AND proposal_minor IS NOT NULL AND ceiling_minor>=proposal_minor)),
 CHECK ((state='accepted')=(applied_revision IS NOT NULL)),
 CHECK ((state='support')=(support_case_id IS NOT NULL)),
 CHECK (state NOT IN ('accepted','declined','support') OR decision_key IS NOT NULL)
);
CREATE INDEX ride_destination_changes_history ON mobility.ride_destination_changes(ride_id,created_at DESC,id DESC);
CREATE UNIQUE INDEX ride_destination_changes_active ON mobility.ride_destination_changes(ride_id)
 WHERE state IN ('requested','proposed');

-- +goose StatementBegin
CREATE FUNCTION mobility.destination_change_json(c mobility.ride_destination_changes) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',c.id,'rideId',c.ride_id,'baseRevision',c.base_revision,
  'state',CASE WHEN c.state IN ('requested','proposed') AND c.expires_at<=clock_timestamp() THEN 'expired' ELSE c.state END,
  'original',c.original_terms,'destination',jsonb_strip_nulls(jsonb_build_object('areaId',c.area_id,'address',c.address,
   'accessNote',c.access_note,'latitude',c.latitude,'longitude',c.longitude)),
  'proposalMinor',c.proposal_minor,'ceilingMinor',c.ceiling_minor,'basis',c.basis,
  'expiresAt',c.expires_at,'appliedRevision',c.applied_revision,'supportCaseId',c.support_case_id);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.destination_change_json(c mobility.ride_destination_changes) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION mobility.read_destination_change(subject uuid,target bigint,change_id uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; r mobility.rides; c mobility.ride_destination_changes;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
 SELECT * INTO r FROM mobility.rides WHERE id=target AND (customer_person_id=actor OR
  (captain_person_id=actor AND status='in_progress' AND EXISTS
   (SELECT FROM fulfillment.captains WHERE person_id=actor AND active)));
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO c FROM mobility.ride_destination_changes WHERE ride_id=target AND (change_id IS NULL OR id=change_id) ORDER BY created_at DESC,id DESC LIMIT 1;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF actor IS DISTINCT FROM r.customer_person_id AND
  (c.captain_id<>actor OR c.base_revision<>r.revision OR c.state NOT IN ('requested','proposed') OR c.expires_at<=clock_timestamp())
 THEN RETURN '404'::jsonb; END IF;
 RETURN mobility.destination_change_json(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.read_destination_change(subject uuid,target bigint,change_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.read_destination_change(subject uuid,target bigint,change_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION mobility.change_ride_destination(subject uuid,target bigint,change_id uuid,action text,command_key uuid,expected bigint,area bigint,address text,note text,lat double precision,lng double precision,amount bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; r mobility.rides; c mobility.ride_destination_changes; estimate jsonb; cap bigint; case_result jsonb;
BEGIN
 IF change_id IS NULL OR change_id='00000000-0000-0000-0000-000000000000'::uuid OR expected IS NULL OR expected<1 OR
  action IS NULL OR action NOT IN ('request','propose','accept','decline','support') THEN RETURN '400'::jsonb; END IF;
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 SELECT * INTO r FROM mobility.rides WHERE id=target FOR UPDATE;
 IF NOT FOUND OR actor IS NULL OR (action='propose' AND r.captain_person_id IS DISTINCT FROM actor) OR
  (action<>'propose' AND r.customer_person_id IS DISTINCT FROM actor) THEN RETURN '404'::jsonb; END IF;
 IF action IN ('propose','accept') THEN
  PERFORM 1 FROM fulfillment.captains WHERE person_id=r.captain_person_id AND active FOR SHARE;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 END IF;
 SELECT * INTO c FROM mobility.ride_destination_changes WHERE id=change_id AND ride_id=target FOR UPDATE;
 IF action='propose' AND (r.status<>'in_progress' OR c.id IS NULL OR c.base_revision<>r.revision OR
  c.state NOT IN ('requested','proposed') OR c.expires_at<=clock_timestamp()) THEN RETURN '409'::jsonb; END IF;
 IF action='request' THEN
  IF command_key IS NOT NULL OR amount IS NOT NULL OR area IS NULL OR address IS NULL OR lat IS NULL OR lng IS NULL OR
   area<=0 OR char_length(address) NOT BETWEEN 1 AND 240 OR address<>btrim(address) OR address ~ '[[:cntrl:]]' OR
   (note IS NOT NULL AND (char_length(note) NOT BETWEEN 1 AND 160 OR note<>btrim(note) OR note ~ '[[:cntrl:]]')) OR
   NOT (lat BETWEEN -90 AND 90 AND lng BETWEEN -180 AND 180) THEN RETURN '400'::jsonb; END IF;
  IF c.id IS NOT NULL THEN
   IF (c.passenger_id,c.base_revision,c.area_id,c.address,c.access_note,c.latitude,c.longitude)
    IS DISTINCT FROM (actor,expected,area,address,note,lat,lng) THEN RETURN '409'::jsonb; END IF;
   RETURN mobility.destination_change_json(c);
  END IF;
  IF r.status<>'in_progress' OR r.revision<>expected OR r.captain_person_id IS NULL OR
   r.fare_minor IS NULL OR r.fare_approved_revision IS NULL OR
   (r.dropoff_area_id,r.dropoff_address,r.dropoff_access_note,r.dropoff_latitude,r.dropoff_longitude)
    IS NOT DISTINCT FROM (area,address,note,lat,lng) THEN RETURN '409'::jsonb; END IF;
  -- The existing booking flow authorizes the Customer as payer by selecting
  -- an offer or explicitly enabling the bounded automatic selection.
  IF NOT EXISTS (SELECT FROM mobility.ride_fare_offers o WHERE o.ride_id=target
   AND o.captain_id=r.captain_person_id AND o.selected_at IS NOT NULL AND o.currency=r.fare_currency
   AND (o.amount_minor=r.fare_minor OR EXISTS (
    SELECT FROM mobility.ride_destination_changes prior WHERE prior.ride_id=target AND prior.state='accepted'
     AND prior.passenger_id=actor AND prior.captain_id=r.captain_person_id
     AND prior.applied_revision<=r.revision AND prior.proposal_minor=r.fare_minor)))
  THEN RETURN '409'::jsonb; END IF;
  PERFORM geography.require_active_service_areas(r.pickup_area_id,area);
  IF r.intermediate_area_id IS NOT NULL THEN PERFORM geography.require_active_service_areas(r.intermediate_area_id,area); END IF;
  UPDATE mobility.ride_destination_changes SET state='expired'
   WHERE ride_id=target AND state IN ('requested','proposed') AND (expires_at<=clock_timestamp() OR base_revision<>r.revision);
  IF EXISTS(SELECT FROM mobility.ride_destination_changes WHERE ride_id=target AND state IN ('requested','proposed'))
   THEN RETURN '409'::jsonb; END IF;
  estimate:=CASE WHEN r.pickup_latitude IS NOT NULL AND (r.intermediate_area_id IS NULL OR r.intermediate_latitude IS NOT NULL)
   THEN mobility.estimate_ride_fare_route(r.pickup_latitude,r.pickup_longitude,lat,lng,
    r.intermediate_latitude,r.intermediate_longitude,r.vehicle_class)
   ELSE jsonb_build_object('minimumFareMinor',(mobility.estimate_ride_fare(0,0,0,0,r.vehicle_class)->>'minimumFareMinor')::bigint,
     'currency',r.fare_currency,'isEstimate',true,'basisSummary','الحد الأدنى عند غياب إحداثيات الانطلاق') END;
  cap:=coalesce((estimate->>'estimatedTotalMinor')::bigint,(estimate->>'minimumFareMinor')::bigint)*2;
  INSERT INTO mobility.ride_destination_changes(id,ride_id,passenger_id,captain_id,base_revision,original_terms,
   area_id,address,access_note,latitude,longitude,state,expires_at,ceiling_minor,basis)
   VALUES(change_id,target,actor,r.captain_person_id,r.revision,
    jsonb_strip_nulls(jsonb_build_object('areaId',r.dropoff_area_id,'address',r.dropoff_address,
     'accessNote',r.dropoff_access_note,'latitude',r.dropoff_latitude,'longitude',r.dropoff_longitude,
     'fareMinor',r.fare_minor,'currency',r.fare_currency)),area,address,note,lat,lng,
    'requested',clock_timestamp()+interval '2 minutes',cap,
    jsonb_strip_nulls(jsonb_build_object('currency',estimate->>'currency','isEstimate',true,
     'basisSummary',estimate->>'basisSummary','estimatedTotalMinor',estimate->'estimatedTotalMinor',
     'minimumFareMinor',estimate->'minimumFareMinor'))) RETURNING * INTO c;
  RETURN mobility.destination_change_json(c);
 END IF;
 IF c.id IS NULL THEN RETURN '404'::jsonb; END IF;
 IF command_key IS NULL OR command_key='00000000-0000-0000-0000-000000000000'::uuid OR
  area IS NOT NULL OR address IS NOT NULL OR note IS NOT NULL OR lat IS NOT NULL OR lng IS NOT NULL OR
  (action='propose' AND (amount IS NULL OR amount NOT BETWEEN 1 AND 9007199254740991)) OR
  (action<>'propose' AND amount IS NOT NULL) THEN RETURN '400'::jsonb; END IF;
 IF expected<>c.base_revision OR c.captain_id IS DISTINCT FROM r.captain_person_id OR c.passenger_id<>r.customer_person_id
  THEN RETURN '409'::jsonb; END IF;
 IF action='propose' AND c.proposal_key=command_key THEN
  IF c.proposal_minor<>amount THEN RETURN '409'::jsonb; END IF;
  RETURN mobility.destination_change_json(c);
 END IF;
 IF action<>'propose' AND c.decision_key=command_key THEN
  IF c.state IS DISTINCT FROM (CASE action WHEN 'accept' THEN 'accepted' WHEN 'decline' THEN 'declined' ELSE 'support' END)
   THEN RETURN '409'::jsonb; END IF;
  RETURN mobility.destination_change_json(c);
 END IF;
 IF r.status<>'in_progress' OR r.revision<>expected OR c.expires_at<=clock_timestamp() OR
  c.state NOT IN ('requested','proposed') THEN RETURN '409'::jsonb; END IF;
 IF action='propose' THEN
  IF c.state<>'requested' THEN RETURN '409'::jsonb; END IF;
  PERFORM geography.require_active_service_areas(r.pickup_area_id,c.area_id);
  IF r.intermediate_area_id IS NOT NULL THEN PERFORM geography.require_active_service_areas(r.intermediate_area_id,c.area_id); END IF;
  cap:=c.ceiling_minor;
  IF amount>cap THEN RETURN '400'::jsonb; END IF;
  UPDATE mobility.ride_destination_changes SET state='proposed',proposal_key=command_key,proposal_minor=amount,
   expires_at=clock_timestamp()+interval '2 minutes' WHERE id=change_id RETURNING * INTO c;
 ELSE
  IF action='accept' THEN
   IF c.state<>'proposed' THEN RETURN '409'::jsonb; END IF;
   PERFORM geography.require_active_service_areas(r.pickup_area_id,c.area_id);
   IF r.intermediate_area_id IS NOT NULL THEN PERFORM geography.require_active_service_areas(r.intermediate_area_id,c.area_id); END IF;
   UPDATE mobility.ride_destination_changes SET state='accepted',decision_key=command_key,applied_revision=r.revision+1
    WHERE id=change_id RETURNING * INTO c;
   UPDATE mobility.rides SET dropoff_area_id=c.area_id,dropoff_address=c.address,dropoff_access_note=c.access_note,
    dropoff_latitude=c.latitude,dropoff_longitude=c.longitude,fare_minor=c.proposal_minor,
    fare_approved_revision=revision+1,revision=revision+1,updated_at=clock_timestamp() WHERE id=target;
  ELSIF action='support' THEN
   case_result:=support.create_ride_case(subject,target,command_key,'تغيير وجهة غير آمن',
    'طلب الراكب مساعدة لأن متابعة الوجهة الأصلية غير آمنة.');
   IF jsonb_typeof(case_result)<>'object' THEN RETURN '409'::jsonb; END IF;
   UPDATE mobility.ride_destination_changes SET state='support',decision_key=command_key,
    support_case_id=(case_result->>'id')::bigint WHERE id=change_id RETURNING * INTO c;
  ELSE
   UPDATE mobility.ride_destination_changes SET state='declined',decision_key=command_key WHERE id=change_id RETURNING * INTO c;
  END IF;
 END IF;
 RETURN mobility.destination_change_json(c);
EXCEPTION WHEN invalid_parameter_value THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.change_ride_destination(subject uuid,target bigint,change_id uuid,action text,command_key uuid,expected bigint,area bigint,address text,note text,lat double precision,lng double precision,amount bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.change_ride_destination(subject uuid,target bigint,change_id uuid,action text,command_key uuid,expected bigint,area bigint,address text,note text,lat double precision,lng double precision,amount bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION mobility.operator_read_destination_change(target bigint,change_id uuid) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce((SELECT mobility.destination_change_json(c) FROM mobility.ride_destination_changes c
  WHERE c.ride_id=target AND (change_id IS NULL OR c.id=change_id) ORDER BY c.created_at DESC,c.id DESC LIMIT 1),'404'::jsonb);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.operator_read_destination_change(target bigint,change_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.operator_read_destination_change(target bigint,change_id uuid) TO scope_runtime;

-- Only authorized full ride projections use this function.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.ride_json(r mobility.rides) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', r.id, 'customerPersonId', r.customer_person_id,
        'captainPersonId', r.captain_person_id, 'pickupAreaId', r.pickup_area_id,
        'pickupAddress', r.pickup_address, 'pickupAccessNote', r.pickup_access_note,
        'pickupLatitude', r.pickup_latitude, 'pickupLongitude', r.pickup_longitude,
        'dropoffAreaId', r.dropoff_area_id, 'dropoffAddress', r.dropoff_address,
        'dropoffAccessNote', r.dropoff_access_note, 'dropoffLatitude', r.dropoff_latitude,
        'dropoffLongitude', r.dropoff_longitude, 'intermediateStop', CASE WHEN r.intermediate_area_id IS NULL THEN NULL ELSE jsonb_strip_nulls(jsonb_build_object('areaId',r.intermediate_area_id,'address',r.intermediate_address,'accessNote',r.intermediate_access_note,'latitude',r.intermediate_latitude,'longitude',r.intermediate_longitude)) END, 'vehicleClass', r.vehicle_class, 'status', r.status,
        'fareMinor', r.fare_minor, 'fareCurrency', r.fare_currency,
        'fareApproved', r.fare_approved_revision IS NOT NULL, 'rating', r.rating,
        'revision', r.revision, 'createdAt', r.created_at, 'updatedAt', r.updated_at
    ) || CASE WHEN r.reservation_id IS NULL THEN '{}'::jsonb ELSE jsonb_strip_nulls(jsonb_build_object('assignedVehicle', (SELECT jsonb_build_object(
        'vehicleType', h.snapshot ->> 'vehicle_type', 'plateNumber', h.snapshot ->> 'plate_number',
        'makeModel', h.snapshot ->> 'make_model', 'color', h.snapshot ->> 'color')
      FROM fulfillment.vehicle_assignment_reservations vr
      JOIN LATERAL (
        SELECT vh.snapshot FROM fulfillment.vehicle_registry_history vh
        WHERE vh.vehicle_id = vr.vehicle_id
          AND (vh.snapshot ->> 'identity_revision')::bigint = vr.identity_revision
          AND vh.recorded_at <= vr.created_at
        ORDER BY vh.revision DESC LIMIT 1
      ) h ON true
      WHERE vr.id = r.reservation_id AND vr.kind = 'ride' AND vr.task_id = r.id))) END || coalesce((SELECT jsonb_build_object('destinationChange',mobility.destination_change_json(c))
      FROM mobility.ride_destination_changes c WHERE c.ride_id=r.id AND r.status='in_progress'
       AND c.base_revision=r.revision AND c.state IN ('requested','proposed') AND c.expires_at>statement_timestamp()
      ORDER BY c.created_at DESC,c.id DESC LIMIT 1),'{}'::jsonb);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.ride_json(r mobility.rides) FROM PUBLIC;
