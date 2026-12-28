-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION mobility.guard_ride_offer_commitment() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF (NEW.fare_minor,NEW.fare_currency,NEW.fare_approved_revision) IS DISTINCT FROM
    (OLD.fare_minor,OLD.fare_currency,OLD.fare_approved_revision) OR
    (NEW.captain_person_id IS DISTINCT FROM OLD.captain_person_id AND NEW.captain_person_id IS NOT NULL) THEN
  IF NOT EXISTS(SELECT FROM mobility.ride_fare_offers o WHERE o.ride_id=NEW.id AND o.selected_at IS NOT NULL
    AND o.amount_minor=NEW.fare_minor AND o.currency=NEW.fare_currency
    AND (NEW.captain_person_id IS NULL OR o.captain_id=NEW.captain_person_id)) THEN
   RAISE EXCEPTION 'A selected Captain offer is required' USING ERRCODE='40001';
  END IF;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.guard_ride_offer_commitment() FROM PUBLIC;
CREATE TRIGGER guard_ride_offer_commitment BEFORE UPDATE ON mobility.rides
 FOR EACH ROW EXECUTE FUNCTION mobility.guard_ride_offer_commitment();
