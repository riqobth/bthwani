-- +goose Up

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.captain_transition_ride_with_vehicle(subject uuid, target_id bigint, expected_revision bigint, action text, p_vehicle_id bigint, p_selection_revision bigint, p_identity_revision bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    available_until timestamptz;
    existing mobility.rides;
    gate_active boolean;
    receipt jsonb;
    res_id bigint;
BEGIN
    SELECT active INTO gate_active FROM fulfillment.vehicle_assignment_activation WHERE id = 1 FOR SHARE;
    SELECT c.person_id, c.available_until INTO cap_id, available_until
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject
    FOR SHARE OF c;
    IF cap_id IS NULL THEN RETURN NULL; END IF;
    SELECT * INTO existing FROM mobility.rides WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF action = 'accept' THEN
        IF available_until IS NULL OR available_until <= clock_timestamp() THEN
            RAISE EXCEPTION 'captain is unavailable for new offers' USING ERRCODE = '40001';
        END IF;
        IF EXISTS (
            SELECT 1 FROM fulfillment.vehicle_registry_selections sel
            JOIN fulfillment.registered_vehicle_holds h ON h.vehicle_id = sel.vehicle_id AND h.released_at IS NULL
            WHERE sel.captain_person_id = cap_id
        ) THEN
            RAISE EXCEPTION 'captain vehicle is under safety hold' USING ERRCODE = '40001';
        END IF;
    END IF;
    IF existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'ride revision conflict' USING ERRCODE = '40001';
    END IF;
    IF action = 'accept' AND existing.status = 'requested' THEN
        IF existing.fare_approved_revision IS DISTINCT FROM existing.revision THEN
            RAISE EXCEPTION 'ride fare not approved' USING ERRCODE = '40001';
        END IF;
        BEGIN
            PERFORM geography.require_active_service_areas(existing.pickup_area_id, existing.dropoff_area_id);
            IF existing.intermediate_area_id IS NOT NULL THEN
                PERFORM geography.require_active_service_areas(existing.pickup_area_id, existing.intermediate_area_id);
            END IF;
        EXCEPTION WHEN invalid_parameter_value THEN
            RAISE EXCEPTION 'ride service area unavailable' USING ERRCODE = '40001';
        END;
        res_id := NULL;
        IF gate_active THEN
            IF p_vehicle_id IS NULL OR p_selection_revision IS NULL OR p_identity_revision IS NULL THEN
                RAISE EXCEPTION 'vehicle binding required after activation' USING ERRCODE = '40001';
            END IF;
            receipt := fulfillment.reserve_vehicle_assignment(
                'ride', target_id, existing.revision + 1, cap_id,
                p_vehicle_id, p_selection_revision, p_identity_revision, existing.vehicle_class
            );
            res_id := (receipt ->> 'reservationId')::bigint;
        END IF;
        UPDATE mobility.rides
        SET status = 'assigned', captain_person_id = cap_id, reservation_id = res_id,
            revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSIF action = 'arrive' AND existing.status = 'assigned' AND existing.captain_person_id = cap_id THEN
        UPDATE mobility.rides
        SET status = 'arrived', revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSIF action = 'start' AND existing.status = 'arrived' AND existing.captain_person_id = cap_id THEN
        UPDATE mobility.rides
        SET status = 'in_progress', revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSIF action = 'complete' AND existing.status = 'in_progress' AND existing.captain_person_id = cap_id THEN
        PERFORM fulfillment.finish_vehicle_assignment('ride', target_id, existing.reservation_id, 'completed');
        UPDATE mobility.rides
        SET status = 'completed', revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSE
        RAISE EXCEPTION 'invalid ride transition' USING ERRCODE = '22023';
    END IF;
    RETURN mobility.ride_json(existing);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.captain_transition_ride_with_vehicle(subject uuid, target_id bigint, expected_revision bigint, action text, p_vehicle_id bigint, p_selection_revision bigint, p_identity_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.captain_transition_ride_with_vehicle(subject uuid, target_id bigint, expected_revision bigint, action text, p_vehicle_id bigint, p_selection_revision bigint, p_identity_revision bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.captain_list_rides(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    available_until timestamptz;
    has_hold boolean;
BEGIN
    SELECT c.person_id, c.available_until INTO cap_id, available_until
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject;
    IF cap_id IS NULL THEN
        RETURN NULL;
    END IF;
    SELECT EXISTS (
        SELECT 1 FROM fulfillment.vehicle_registry_selections sel
        JOIN fulfillment.registered_vehicle_holds h ON h.vehicle_id = sel.vehicle_id AND h.released_at IS NULL
        WHERE sel.captain_person_id = cap_id
    ) INTO has_hold;
    RETURN coalesce((
        SELECT jsonb_agg(CASE WHEN r.captain_person_id = cap_id THEN mobility.ride_json(r)
          ELSE jsonb_build_object('id',r.id,'status',r.status,'revision',r.revision,
            'pickupAreaId',r.pickup_area_id,'dropoffAreaId',r.dropoff_area_id,
            'pickupAreaName',(SELECT a.name || ' — ' || c.name FROM geography.service_areas a JOIN geography.cities c ON c.id=a.city_id WHERE a.id=r.pickup_area_id),'dropoffAreaName',(SELECT a.name || ' — ' || c.name FROM geography.service_areas a JOIN geography.cities c ON c.id=a.city_id WHERE a.id=r.dropoff_area_id),
            'vehicleClass',r.vehicle_class,'fareMinor',r.fare_minor,'fareCurrency',r.fare_currency,
            'offerEstimateMinor',(mobility.ride_offer_estimate(r)->>'estimatedTotalMinor')::bigint,
            'offerCeilingMinor',(mobility.ride_offer_estimate(r)->>'estimatedTotalMinor')::bigint*2,
            'offerCurrency','YER','myOffer',(SELECT mobility.ride_offer_json(o) FROM mobility.ride_fare_offers o
              WHERE o.ride_id=r.id AND o.captain_id=cap_id),
            'createdAt',r.created_at,'updatedAt',r.updated_at) END ORDER BY r.id DESC)
        FROM mobility.rides r
        WHERE (r.status = 'requested' AND NOT has_hold AND fulfillment.captain_shift_allows_assignment(cap_id) AND available_until > statement_timestamp()
               AND NOT EXISTS (
                   SELECT 1 FROM unnest(array_remove(ARRAY[r.pickup_area_id, r.dropoff_area_id, r.intermediate_area_id],NULL)) requested(id)
                   LEFT JOIN geography.service_areas a ON a.id = requested.id
                   LEFT JOIN geography.cities c ON c.id = a.city_id
                   WHERE a.active IS DISTINCT FROM true OR c.active IS DISTINCT FROM true
               ))
           OR r.captain_person_id = cap_id
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.captain_list_rides(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.captain_list_rides(subject uuid) TO scope_runtime;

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
 IF r.intermediate_area_id IS NOT NULL THEN PERFORM geography.require_active_service_areas(r.pickup_area_id,r.intermediate_area_id); END IF;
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
