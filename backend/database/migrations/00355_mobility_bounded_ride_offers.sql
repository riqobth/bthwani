-- +goose Up
-- Synthetic estimate policy for local development. A Captain may make one
-- offer per ride, and the first five offers remain valid for two minutes.
ALTER TABLE mobility.rides ADD COLUMN auto_fare_ceiling_minor bigint
 CHECK (auto_fare_ceiling_minor BETWEEN 1 AND 9007199254740991);

CREATE TABLE mobility.ride_fare_offers (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY CHECK (id BETWEEN 1 AND 9007199254740991),
 ride_id bigint NOT NULL REFERENCES mobility.rides(id),
 captain_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
 amount_minor bigint NOT NULL CHECK (amount_minor BETWEEN 1 AND 9007199254740991),
 ceiling_minor bigint NOT NULL CHECK (ceiling_minor>=amount_minor AND ceiling_minor<=9007199254740991),
 currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
 vehicle_id bigint, selection_revision bigint, identity_revision bigint,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 expires_at timestamptz NOT NULL,
 selected_at timestamptz,
 CHECK ((vehicle_id IS NULL AND selection_revision IS NULL AND identity_revision IS NULL) OR
        (vehicle_id>0 AND selection_revision>0 AND identity_revision>0)),
 UNIQUE(ride_id,captain_id)
);
CREATE UNIQUE INDEX ride_fare_offers_selected ON mobility.ride_fare_offers(ride_id) WHERE selected_at IS NOT NULL;

-- +goose StatementBegin
CREATE FUNCTION mobility.ride_offer_estimate(r mobility.rides) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT CASE WHEN r.pickup_latitude IS NOT NULL AND r.dropoff_latitude IS NOT NULL
  THEN mobility.estimate_ride_fare(r.pickup_latitude,r.pickup_longitude,r.dropoff_latitude,r.dropoff_longitude,r.vehicle_class)
  ELSE mobility.estimate_ride_fare(0,0,0,0,r.vehicle_class) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.ride_offer_estimate(r mobility.rides) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION mobility.ride_offer_json(o mobility.ride_fare_offers) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',o.id,'rideId',o.ride_id,'captainId',o.captain_id,
  'amountMinor',o.amount_minor,'ceilingMinor',o.ceiling_minor,'currency',o.currency,
  'expiresAt',o.expires_at,'selected',o.selected_at IS NOT NULL);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.ride_offer_json(o mobility.ride_fare_offers) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION mobility.customer_ride_offers(subject uuid, target bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE r mobility.rides; actor bigint; offers jsonb;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 SELECT * INTO r FROM mobility.rides WHERE id=target AND customer_person_id=actor;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT coalesce(jsonb_agg(mobility.ride_offer_json(o) ORDER BY o.id),'[]'::jsonb) INTO offers
 FROM mobility.ride_fare_offers o WHERE o.ride_id=target AND o.expires_at>clock_timestamp()
  AND r.status='requested';
 RETURN jsonb_build_object('revision',r.revision,'autoCeilingMinor',r.auto_fare_ceiling_minor,'offers',offers);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.customer_ride_offers(subject uuid, target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.customer_ride_offers(subject uuid, target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION mobility.set_ride_auto_ceiling(subject uuid, target bigint, expected bigint, ceiling bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; r mobility.rides;
BEGIN
 IF ceiling IS NOT NULL AND ceiling NOT BETWEEN 1 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 SELECT * INTO r FROM mobility.rides WHERE id=target AND customer_person_id=actor FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF r.status<>'requested' OR r.revision IS DISTINCT FROM expected THEN RETURN '409'::jsonb; END IF;
 IF r.auto_fare_ceiling_minor IS DISTINCT FROM ceiling THEN
  UPDATE mobility.rides SET auto_fare_ceiling_minor=ceiling,revision=revision+1,updated_at=clock_timestamp()
   WHERE id=target;
 END IF;
 RETURN mobility.customer_ride_offers(subject,target);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.set_ride_auto_ceiling(subject uuid, target bigint, expected bigint, ceiling bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.set_ride_auto_ceiling(subject uuid, target bigint, expected bigint, ceiling bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION mobility.select_ride_offer(subject uuid, target bigint, expected bigint, offer bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; captain_subject uuid; r mobility.rides; o mobility.ride_fare_offers;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 SELECT * INTO r FROM mobility.rides WHERE id=target AND customer_person_id=actor FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO o FROM mobility.ride_fare_offers WHERE id=offer AND ride_id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF o.selected_at IS NOT NULL THEN RETURN mobility.ride_json(r); END IF;
 IF r.status<>'requested' OR r.revision IS DISTINCT FROM expected OR o.expires_at<=clock_timestamp() THEN
  RETURN '409'::jsonb;
 END IF;
 SELECT l.provider_subject INTO captain_subject FROM identity.identity_links l
  JOIN fulfillment.captains c ON c.person_id=l.person_id AND c.active AND c.available_until>clock_timestamp()
  WHERE c.person_id=o.captain_id FOR SHARE OF l,c;
 IF NOT FOUND OR NOT fulfillment.captain_shift_allows_assignment(o.captain_id) THEN RETURN '409'::jsonb; END IF;
 UPDATE mobility.ride_fare_offers SET selected_at=clock_timestamp() WHERE id=o.id;
 UPDATE mobility.rides SET fare_minor=o.amount_minor,fare_currency=o.currency,fare_approved_revision=revision+1,
  revision=revision+1,updated_at=clock_timestamp() WHERE id=target RETURNING * INTO r;
 RETURN mobility.captain_transition_ride_with_vehicle(captain_subject,target,r.revision,'accept',
  o.vehicle_id,o.selection_revision,o.identity_revision);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.select_ride_offer(subject uuid, target bigint, expected bigint, offer bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.select_ride_offer(subject uuid, target bigint, expected bigint, offer bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION mobility.submit_ride_offer(subject uuid, target bigint, expected bigint, amount bigint, vehicle bigint, selection bigint, identity_rev bigint) RETURNS jsonb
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
  vehicle_id,selection_revision,identity_revision,expires_at)
 VALUES(target,actor,amount,cap,estimate->>'currency',vehicle,selection,identity_rev,clock_timestamp()+interval '2 minutes')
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
