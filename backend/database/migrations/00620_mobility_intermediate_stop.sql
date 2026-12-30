-- +goose Up
ALTER TABLE mobility.rides ADD COLUMN intermediate_area_id bigint, ADD COLUMN intermediate_address text, ADD COLUMN intermediate_access_note text, ADD COLUMN intermediate_latitude double precision, ADD COLUMN intermediate_longitude double precision,
 ADD CONSTRAINT rides_intermediate_presence_check CHECK ((intermediate_area_id IS NULL) = (intermediate_address IS NULL)),
 ADD CONSTRAINT rides_intermediate_address_check CHECK (intermediate_address IS NULL OR (intermediate_address=btrim(intermediate_address) AND char_length(intermediate_address) BETWEEN 1 AND 240 AND intermediate_address !~ '[[:cntrl:]]')),
 ADD CONSTRAINT rides_intermediate_note_check CHECK (intermediate_access_note IS NULL OR (intermediate_area_id IS NOT NULL AND char_length(intermediate_access_note) BETWEEN 1 AND 160 AND intermediate_access_note !~ '[[:cntrl:]]')),
 ADD CONSTRAINT rides_intermediate_pin_check CHECK ((intermediate_latitude IS NULL AND intermediate_longitude IS NULL) OR (intermediate_area_id IS NOT NULL AND intermediate_latitude IS NOT NULL AND intermediate_longitude IS NOT NULL AND intermediate_latitude=intermediate_latitude AND intermediate_longitude=intermediate_longitude AND intermediate_latitude BETWEEN -90 AND 90 AND intermediate_longitude BETWEEN -180 AND 180));
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text, req uuid, p_access_note text, p_lat double precision, p_lng double precision, d_access_note text, d_lat double precision, d_lng double precision, s_area bigint, s_addr text, s_access_note text, s_lat double precision, s_lng double precision) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    person_id bigint;
    row_out mobility.rides;
    norm_p text := btrim(coalesce(p_addr, ''));
    norm_d text := btrim(coalesce(d_addr, ''));
    norm_p_note text := nullif(btrim(coalesce(p_access_note, '')), '');
    norm_d_note text := nullif(btrim(coalesce(d_access_note, '')), '');
    norm_s text := nullif(btrim(coalesce(s_addr, '')), '');
    norm_s_note text := nullif(btrim(coalesce(s_access_note, '')), '');
BEGIN
    SELECT l.person_id INTO person_id FROM identity.identity_links l WHERE l.provider_subject = subject;
    IF person_id IS NULL THEN
        RETURN NULL;
    END IF;
    IF req = '00000000-0000-0000-0000-000000000000'::uuid THEN
        RAISE EXCEPTION 'invalid request ID' USING ERRCODE = '22023';
    END IF;
    IF p_area IS NULL OR p_area <= 0 OR d_area IS NULL OR d_area <= 0 THEN
        RAISE EXCEPTION 'invalid service area' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_p) NOT BETWEEN 1 AND 240 OR norm_p ~ '[[:cntrl:]]'
       OR char_length(norm_d) NOT BETWEEN 1 AND 240 OR norm_d ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid ride address' USING ERRCODE = '22023';
    END IF;
    IF (s_area IS NULL) IS DISTINCT FROM (norm_s IS NULL) OR (s_area IS NOT NULL AND s_area <= 0) OR (norm_s IS NOT NULL AND (char_length(norm_s) NOT BETWEEN 1 AND 240 OR norm_s ~ '[[:cntrl:]]')) THEN RAISE EXCEPTION 'invalid intermediate stop' USING ERRCODE = '22023'; END IF;
    IF v_class IS NULL OR v_class NOT IN ('economy', 'comfort', 'motorcycle') THEN
        RAISE EXCEPTION 'invalid vehicle class' USING ERRCODE = '22023';
    END IF;
    IF (norm_p_note IS NOT NULL AND (char_length(norm_p_note) > 160 OR norm_p_note ~ '[[:cntrl:]]'))
       OR (norm_d_note IS NOT NULL AND (char_length(norm_d_note) > 160 OR norm_d_note ~ '[[:cntrl:]]')) OR (norm_s_note IS NOT NULL AND (s_area IS NULL OR char_length(norm_s_note) > 160 OR norm_s_note ~ '[[:cntrl:]]')) THEN
        RAISE EXCEPTION 'invalid ride access note' USING ERRCODE = '22023';
    END IF;
    IF (p_lat IS NULL) IS DISTINCT FROM (p_lng IS NULL)
       OR (p_lat IS NOT NULL AND (p_lat <> p_lat OR p_lng <> p_lng OR p_lat < -90 OR p_lat > 90 OR p_lng < -180 OR p_lng > 180)) THEN
        RAISE EXCEPTION 'invalid pickup coordinates' USING ERRCODE = '22023';
    END IF;
    IF (s_lat IS NULL) IS DISTINCT FROM (s_lng IS NULL) OR (s_lat IS NOT NULL AND (s_area IS NULL OR s_lat <> s_lat OR s_lng <> s_lng OR s_lat < -90 OR s_lat > 90 OR s_lng < -180 OR s_lng > 180)) THEN RAISE EXCEPTION 'invalid intermediate stop coordinates' USING ERRCODE = '22023'; END IF;
    IF (d_lat IS NULL) IS DISTINCT FROM (d_lng IS NULL)
       OR (d_lat IS NOT NULL AND (d_lat <> d_lat OR d_lng <> d_lng OR d_lat < -90 OR d_lat > 90 OR d_lng < -180 OR d_lng > 180)) THEN
        RAISE EXCEPTION 'invalid dropoff coordinates' USING ERRCODE = '22023';
    END IF;
    INSERT INTO mobility.rides (
        customer_person_id, pickup_area_id, pickup_address, dropoff_area_id, dropoff_address,
        vehicle_class, request_id,
        pickup_access_note, pickup_latitude, pickup_longitude,
        dropoff_access_note, dropoff_latitude, dropoff_longitude, intermediate_area_id, intermediate_address, intermediate_access_note, intermediate_latitude, intermediate_longitude
    ) VALUES (
        person_id, p_area, norm_p, d_area, norm_d,
        v_class, req,
        norm_p_note, p_lat, p_lng,
        norm_d_note, d_lat, d_lng, s_area, norm_s, norm_s_note, s_lat, s_lng
    ) ON CONFLICT (customer_person_id, request_id) DO NOTHING RETURNING * INTO row_out;
    IF NOT FOUND THEN
        SELECT r.* INTO STRICT row_out
        FROM mobility.rides r
        WHERE r.customer_person_id = person_id AND r.request_id = req;
        IF (row_out.pickup_area_id, row_out.pickup_address, row_out.dropoff_area_id,
            row_out.dropoff_address, row_out.vehicle_class,
            row_out.pickup_access_note, row_out.pickup_latitude, row_out.pickup_longitude,
            row_out.dropoff_access_note, row_out.dropoff_latitude, row_out.dropoff_longitude, row_out.intermediate_area_id, row_out.intermediate_address, row_out.intermediate_access_note, row_out.intermediate_latitude, row_out.intermediate_longitude)
            IS DISTINCT FROM (p_area, norm_p, d_area, norm_d, v_class,
            norm_p_note, p_lat, p_lng, norm_d_note, d_lat, d_lng, s_area, norm_s, norm_s_note, s_lat, s_lng) THEN
            RAISE EXCEPTION 'ride request ID already used for a different intent' USING ERRCODE = '23505';
        END IF;
    ELSE
        PERFORM geography.require_active_service_areas(p_area, d_area);
        IF s_area IS NOT NULL THEN PERFORM geography.require_active_service_areas(p_area, s_area); PERFORM geography.require_active_service_areas(s_area, d_area); END IF;
    END IF;
    RETURN mobility.ride_json(row_out);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text, req uuid, p_access_note text, p_lat double precision, p_lng double precision, d_access_note text, d_lat double precision, d_lng double precision, s_area bigint, s_addr text, s_access_note text, s_lat double precision, s_lng double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text, req uuid, p_access_note text, p_lat double precision, p_lng double precision, d_access_note text, d_lat double precision, d_lng double precision, s_area bigint, s_addr text, s_access_note text, s_lat double precision, s_lng double precision) TO scope_runtime;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text, req uuid, p_access_note text, p_lat double precision, p_lng double precision, d_access_note text, d_lat double precision, d_lng double precision) RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$ SELECT mobility.request_ride(subject,p_area,p_addr,d_area,d_addr,v_class,req,p_access_note,p_lat,p_lng,d_access_note,d_lat,d_lng,NULL,NULL,NULL,NULL,NULL); $$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text, req uuid, p_access_note text, p_lat double precision, p_lng double precision, d_access_note text, d_lat double precision, d_lng double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text, req uuid, p_access_note text, p_lat double precision, p_lng double precision, d_access_note text, d_lat double precision, d_lng double precision) TO scope_runtime;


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
      WHERE vr.id = r.reservation_id AND vr.kind = 'ride' AND vr.task_id = r.id))) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.ride_json(r mobility.rides) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION mobility.estimate_ride_fare_route(p_pickup_lat double precision,p_pickup_lng double precision,p_dropoff_lat double precision,p_dropoff_lng double precision,p_intermediate_lat double precision,p_intermediate_lng double precision,p_vehicle_class text) RETURNS jsonb
 LANGUAGE plpgsql STABLE SET search_path TO 'pg_catalog' AS $$
DECLARE meters double precision; km double precision; base_minor bigint; per_km_minor bigint; min_minor bigint;
 distance_minor bigint; total_minor bigint; minimum_applied boolean;
BEGIN
 IF p_pickup_lat IS NULL OR p_pickup_lng IS NULL OR p_pickup_lat NOT BETWEEN -90 AND 90 OR p_pickup_lng NOT BETWEEN -180 AND 180 OR
  p_dropoff_lat IS NULL OR p_dropoff_lng IS NULL OR p_dropoff_lat NOT BETWEEN -90 AND 90 OR p_dropoff_lng NOT BETWEEN -180 AND 180 OR
  (p_intermediate_lat IS NULL) IS DISTINCT FROM (p_intermediate_lng IS NULL) OR
  (p_intermediate_lat IS NOT NULL AND (p_intermediate_lat NOT BETWEEN -90 AND 90 OR p_intermediate_lng NOT BETWEEN -180 AND 180)) OR
  p_vehicle_class IS NULL OR p_vehicle_class NOT IN ('economy','comfort','motorcycle') THEN RETURN '400'::jsonb; END IF;
 IF p_vehicle_class='motorcycle' THEN base_minor:=30000;per_km_minor:=15000;min_minor:=50000;
 ELSIF p_vehicle_class='comfort' THEN base_minor:=80000;per_km_minor:=35000;min_minor:=120000;
 ELSE base_minor:=50000;per_km_minor:=25000;min_minor:=80000; END IF;
 meters:=CASE WHEN p_intermediate_lat IS NULL THEN
  geography.haversine_meters(p_pickup_lat,p_pickup_lng,p_dropoff_lat,p_dropoff_lng)
 ELSE geography.haversine_meters(p_pickup_lat,p_pickup_lng,p_intermediate_lat,p_intermediate_lng)+
  geography.haversine_meters(p_intermediate_lat,p_intermediate_lng,p_dropoff_lat,p_dropoff_lng) END;
 km:=round((meters/1000.0)::numeric,2)::double precision;
 distance_minor:=round((km*per_km_minor)::numeric)::bigint; total_minor:=base_minor+distance_minor;
 minimum_applied:=total_minor<min_minor; total_minor:=greatest(total_minor,min_minor);
 RETURN jsonb_build_object('vehicleClass',p_vehicle_class,'currency','YER','distanceKm',km,'baseFareMinor',base_minor,
  'perKmRateMinor',per_km_minor,'distanceFareMinor',distance_minor,'minimumFareMinor',min_minor,
  'minimumApplied',minimum_applied,'estimatedTotalMinor',total_minor,'isEstimate',true,
  'basisSummary',format('تعرفة أساسية + %s كم × سعر الكيلومتر (مع حد أدنى للرحلة)',km),
  'disclaimer','الأجرة تقديرية قبل اختيار عرض الكابتن وقد تختلف حسب المسار الفعلي والانتظار.');
END; $$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.estimate_ride_fare_route(p_pickup_lat double precision,p_pickup_lng double precision,p_dropoff_lat double precision,p_dropoff_lng double precision,p_intermediate_lat double precision,p_intermediate_lng double precision,p_vehicle_class text) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.estimate_ride_fare_route(p_pickup_lat double precision,p_pickup_lng double precision,p_dropoff_lat double precision,p_dropoff_lng double precision,p_intermediate_lat double precision,p_intermediate_lng double precision,p_vehicle_class text) TO scope_runtime;

-- Preserve the two-point entry point for existing callers.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.estimate_ride_fare(p_pickup_lat double precision,p_pickup_lng double precision,p_dropoff_lat double precision,p_dropoff_lng double precision,p_vehicle_class text DEFAULT 'economy') RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT mobility.estimate_ride_fare_route(p_pickup_lat,p_pickup_lng,p_dropoff_lat,p_dropoff_lng,NULL,NULL,p_vehicle_class);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.estimate_ride_fare(p_pickup_lat double precision,p_pickup_lng double precision,p_dropoff_lat double precision,p_dropoff_lng double precision,p_vehicle_class text) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.estimate_ride_fare(p_pickup_lat double precision,p_pickup_lng double precision,p_dropoff_lat double precision,p_dropoff_lng double precision,p_vehicle_class text) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.ride_offer_estimate(r mobility.rides) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT CASE WHEN r.pickup_latitude IS NOT NULL AND r.dropoff_latitude IS NOT NULL AND
  (r.intermediate_area_id IS NULL OR r.intermediate_latitude IS NOT NULL)
  THEN mobility.estimate_ride_fare_route(r.pickup_latitude,r.pickup_longitude,r.dropoff_latitude,r.dropoff_longitude,
   r.intermediate_latitude,r.intermediate_longitude,r.vehicle_class)
  ELSE mobility.estimate_ride_fare(0,0,0,0,r.vehicle_class) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.ride_offer_estimate(r mobility.rides) FROM PUBLIC;


-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.submit_ride_offer(subject uuid, target bigint, expected bigint, amount bigint, vehicle bigint, selection bigint, identity_rev bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; r mobility.rides; o mobility.ride_fare_offers; estimate jsonb; cap bigint;
 customer_subject uuid; sel fulfillment.vehicle_registry_selections; v fulfillment.registered_vehicles;
 gate boolean;
BEGIN
 IF amount IS NULL OR amount NOT BETWEEN 1 AND 9007199254740991 OR expected IS NULL OR expected<1 THEN
  RETURN '400'::jsonb;
 END IF;
 SELECT c.person_id INTO actor FROM identity.identity_links l JOIN fulfillment.captains c
  ON c.person_id=l.person_id AND c.active AND c.available_until>clock_timestamp()
  WHERE l.provider_subject=subject;
 IF NOT FOUND THEN RETURN '403'::jsonb; END IF;
 SELECT * INTO r FROM mobility.rides WHERE id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 -- Both submission and selection lock the ride before the Captain.
 SELECT c.person_id INTO actor FROM identity.identity_links l JOIN fulfillment.captains c
  ON c.person_id=l.person_id AND c.active AND c.available_until>clock_timestamp()
  WHERE l.provider_subject=subject FOR SHARE OF l,c;
 IF NOT FOUND OR NOT fulfillment.captain_shift_allows_assignment(actor) THEN RETURN '403'::jsonb; END IF;
 SELECT * INTO o FROM mobility.ride_fare_offers WHERE ride_id=target AND captain_id=actor;
 IF FOUND THEN
  IF (o.amount_minor,o.vehicle_id,o.selection_revision,o.identity_revision)
   IS DISTINCT FROM (amount,vehicle,selection,identity_rev) THEN RETURN '409'::jsonb; END IF;
  RETURN mobility.ride_offer_json(o);
 END IF;
 IF r.status<>'requested' OR r.revision<>expected OR r.customer_person_id=actor OR
  (SELECT count(*) FROM mobility.ride_fare_offers WHERE ride_id=target)>=5 THEN RETURN '409'::jsonb; END IF;
 PERFORM geography.require_active_service_areas(r.pickup_area_id,r.dropoff_area_id);
 IF EXISTS(SELECT FROM fulfillment.vehicle_registry_selections s JOIN fulfillment.registered_vehicle_holds h
  ON h.vehicle_id=s.vehicle_id AND h.released_at IS NULL WHERE s.captain_person_id=actor) THEN RETURN '409'::jsonb; END IF;
 SELECT active INTO gate FROM fulfillment.vehicle_assignment_activation WHERE id=1 FOR SHARE;
 IF gate THEN
  SELECT * INTO sel FROM fulfillment.vehicle_registry_selections WHERE captain_person_id=actor;
  IF NOT FOUND OR (sel.vehicle_id,sel.revision) IS DISTINCT FROM (vehicle,selection) THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id=vehicle AND captain_person_id=actor
   AND verification_state='verified' AND identity_revision=identity_rev;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  PERFORM fulfillment.check_vehicle_assignment_policy('ride',v,r.vehicle_class);
 ELSIF vehicle IS NOT NULL OR selection IS NOT NULL OR identity_rev IS NOT NULL THEN RETURN '409'::jsonb;
 END IF;
 estimate:=mobility.ride_offer_estimate(r);
 cap:=(estimate->>'estimatedTotalMinor')::bigint*2;
 IF amount>cap THEN RETURN '400'::jsonb; END IF;
 INSERT INTO mobility.ride_fare_offers(ride_id,captain_id,amount_minor,ceiling_minor,currency,
  vehicle_id,selection_revision,identity_revision,expires_at,basis_estimate,basis_minimum_minor)
 VALUES(target,actor,amount,cap,estimate->>'currency',vehicle,selection,identity_rev,clock_timestamp()+interval '2 minutes',
  CASE WHEN r.pickup_latitude IS NOT NULL AND r.dropoff_latitude IS NOT NULL AND (r.intermediate_area_id IS NULL OR r.intermediate_latitude IS NOT NULL) THEN estimate END,
  CASE WHEN r.pickup_latitude IS NULL OR r.dropoff_latitude IS NULL OR (r.intermediate_area_id IS NOT NULL AND r.intermediate_latitude IS NULL) THEN (estimate->>'minimumFareMinor')::bigint END)
 RETURNING * INTO o;
 IF r.auto_fare_ceiling_minor IS NOT NULL AND amount<=r.auto_fare_ceiling_minor THEN
  SELECT provider_subject INTO STRICT customer_subject FROM identity.identity_links WHERE person_id=r.customer_person_id;
  PERFORM mobility.select_ride_offer(customer_subject,target,r.revision,o.id);
  SELECT * INTO o FROM mobility.ride_fare_offers WHERE id=o.id;
 END IF;
 RETURN mobility.ride_offer_json(o);
EXCEPTION WHEN invalid_parameter_value THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.submit_ride_offer(subject uuid, target bigint, expected bigint, amount bigint, vehicle bigint, selection bigint, identity_rev bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.submit_ride_offer(subject uuid, target bigint, expected bigint, amount bigint, vehicle bigint, selection bigint, identity_rev bigint) TO scope_runtime;
