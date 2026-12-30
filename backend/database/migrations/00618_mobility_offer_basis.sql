-- +goose Up
ALTER TABLE mobility.ride_fare_offers
 ADD COLUMN basis_estimate jsonb,
 ADD COLUMN basis_minimum_minor bigint,
 ADD CONSTRAINT ride_fare_offer_basis_check CHECK ((
  (basis_estimate IS NULL AND basis_minimum_minor IS NULL) OR
  (basis_estimate IS NULL AND basis_minimum_minor IS NOT NULL AND basis_minimum_minor>0
   AND basis_minimum_minor::numeric*2=ceiling_minor) OR
  (basis_estimate IS NOT NULL AND basis_minimum_minor IS NULL
   AND jsonb_typeof(basis_estimate)='object' AND basis_estimate->>'isEstimate'='true'
   AND basis_estimate->>'currency'=currency
   AND (basis_estimate->>'estimatedTotalMinor')::numeric*2=ceiling_minor)
 ) IS TRUE);

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.select_ride_offer(subject uuid, target bigint, expected bigint, offer bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; captain_subject uuid; r mobility.rides; o mobility.ride_fare_offers;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 SELECT * INTO r FROM mobility.rides WHERE id=target AND customer_person_id=actor FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO o FROM mobility.ride_fare_offers WHERE id=offer AND ride_id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF o.selected_at IS NOT NULL THEN RETURN mobility.ride_json(r); END IF;
 IF o.basis_estimate IS NULL AND o.basis_minimum_minor IS NULL THEN RETURN '409'::jsonb; END IF;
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
  CASE WHEN r.pickup_latitude IS NOT NULL AND r.dropoff_latitude IS NOT NULL THEN estimate END,
  CASE WHEN r.pickup_latitude IS NULL OR r.dropoff_latitude IS NULL THEN (estimate->>'minimumFareMinor')::bigint END)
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

-- +goose StatementBegin
CREATE FUNCTION mobility.customer_ride_offers_with_basis(subject uuid,target bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE page jsonb; offers jsonb;
BEGIN
 page:=mobility.customer_ride_offers(subject,target);
 IF page IS NULL THEN RETURN NULL; END IF;
 SELECT coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('offer',entry.value,'estimate',o.basis_estimate,
  'minimumFareMinor',o.basis_minimum_minor)) ORDER BY o.id),'[]'::jsonb) INTO offers
 FROM jsonb_array_elements(page->'offers') entry
 JOIN mobility.ride_fare_offers o ON o.id=(entry.value->>'id')::bigint AND o.ride_id=target;
 RETURN jsonb_set(page,'{offers}',offers);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.customer_ride_offers_with_basis(subject uuid,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.customer_ride_offers_with_basis(subject uuid,target bigint) TO scope_runtime;
