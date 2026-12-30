-- +goose Up
-- Accepted amendments may change only the destination and fare, once.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.guard_ride_route() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF (NEW.pickup_area_id,NEW.pickup_address,NEW.pickup_access_note,NEW.pickup_latitude,NEW.pickup_longitude,
     NEW.intermediate_area_id,NEW.intermediate_address,NEW.intermediate_access_note,NEW.intermediate_latitude,NEW.intermediate_longitude,
     NEW.vehicle_class,NEW.customer_person_id,NEW.request_id)
 IS DISTINCT FROM
    (OLD.pickup_area_id,OLD.pickup_address,OLD.pickup_access_note,OLD.pickup_latitude,OLD.pickup_longitude,
     OLD.intermediate_area_id,OLD.intermediate_address,OLD.intermediate_access_note,OLD.intermediate_latitude,OLD.intermediate_longitude,
     OLD.vehicle_class,OLD.customer_person_id,OLD.request_id)
 THEN RAISE EXCEPTION 'Submitted ride route is immutable' USING ERRCODE='40001'; END IF;
 IF (NEW.dropoff_area_id,NEW.dropoff_address,NEW.dropoff_access_note,NEW.dropoff_latitude,NEW.dropoff_longitude)
 IS DISTINCT FROM (OLD.dropoff_area_id,OLD.dropoff_address,OLD.dropoff_access_note,OLD.dropoff_latitude,OLD.dropoff_longitude)
 AND NOT EXISTS (SELECT FROM mobility.ride_destination_changes c WHERE c.ride_id=OLD.id AND c.state='accepted'
  AND c.base_revision=OLD.revision AND c.applied_revision=NEW.revision AND NEW.revision=OLD.revision+1
  AND OLD.status='in_progress' AND NEW.status=OLD.status AND c.captain_id=OLD.captain_person_id
  AND NEW.captain_person_id=OLD.captain_person_id AND c.passenger_id=OLD.customer_person_id
  AND (c.area_id,c.address,c.access_note,c.latitude,c.longitude,c.proposal_minor)
   IS NOT DISTINCT FROM (NEW.dropoff_area_id,NEW.dropoff_address,NEW.dropoff_access_note,NEW.dropoff_latitude,NEW.dropoff_longitude,NEW.fare_minor)
  AND NEW.fare_currency=OLD.fare_currency AND NEW.fare_approved_revision=NEW.revision)
 THEN RAISE EXCEPTION 'Accepted destination change required' USING ERRCODE='40001'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.guard_ride_route() FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.guard_ride_offer_commitment() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF (NEW.fare_minor,NEW.fare_currency,NEW.fare_approved_revision) IS DISTINCT FROM
    (OLD.fare_minor,OLD.fare_currency,OLD.fare_approved_revision) OR
    (NEW.captain_person_id IS DISTINCT FROM OLD.captain_person_id AND NEW.captain_person_id IS NOT NULL) THEN
  IF NOT EXISTS(SELECT FROM mobility.ride_fare_offers o WHERE OLD.status='requested' AND NEW.status IN ('requested','assigned') AND o.ride_id=NEW.id AND o.selected_at IS NOT NULL
    AND o.amount_minor=NEW.fare_minor AND o.currency=NEW.fare_currency
    AND (NEW.captain_person_id IS NULL OR o.captain_id=NEW.captain_person_id))
   AND NOT EXISTS(SELECT FROM mobility.ride_destination_changes c WHERE c.ride_id=NEW.id AND c.state='accepted'
    AND c.base_revision=OLD.revision AND c.applied_revision=NEW.revision AND NEW.revision=OLD.revision+1
    AND c.captain_id=OLD.captain_person_id AND NEW.captain_person_id=OLD.captain_person_id
    AND c.passenger_id=OLD.customer_person_id AND OLD.status='in_progress' AND NEW.status=OLD.status
    AND c.proposal_minor=NEW.fare_minor AND NEW.fare_currency=OLD.fare_currency
    AND NEW.fare_approved_revision=NEW.revision
    AND (c.area_id,c.address,c.access_note,c.latitude,c.longitude)
     IS NOT DISTINCT FROM (NEW.dropoff_area_id,NEW.dropoff_address,NEW.dropoff_access_note,NEW.dropoff_latitude,NEW.dropoff_longitude))
  THEN RAISE EXCEPTION 'An accepted fare commitment is required' USING ERRCODE='40001'; END IF;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.guard_ride_offer_commitment() FROM PUBLIC;
