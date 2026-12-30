-- +goose Up
-- A submitted route is immutable until an explicitly accepted amendment exists.
-- This also keeps every Captain offer bound to the route it priced.
-- +goose StatementBegin
CREATE FUNCTION mobility.guard_ride_route() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF (NEW.pickup_area_id,NEW.pickup_address,NEW.pickup_access_note,NEW.pickup_latitude,NEW.pickup_longitude,
     NEW.intermediate_area_id,NEW.intermediate_address,NEW.intermediate_access_note,NEW.intermediate_latitude,NEW.intermediate_longitude,
     NEW.dropoff_area_id,NEW.dropoff_address,NEW.dropoff_access_note,NEW.dropoff_latitude,NEW.dropoff_longitude,NEW.vehicle_class,NEW.customer_person_id,NEW.request_id)
 IS DISTINCT FROM
    (OLD.pickup_area_id,OLD.pickup_address,OLD.pickup_access_note,OLD.pickup_latitude,OLD.pickup_longitude,
     OLD.intermediate_area_id,OLD.intermediate_address,OLD.intermediate_access_note,OLD.intermediate_latitude,OLD.intermediate_longitude,
     OLD.dropoff_area_id,OLD.dropoff_address,OLD.dropoff_access_note,OLD.dropoff_latitude,OLD.dropoff_longitude,OLD.vehicle_class,OLD.customer_person_id,OLD.request_id)
 THEN RAISE EXCEPTION 'Submitted ride route is immutable' USING ERRCODE='40001'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.guard_ride_route() FROM PUBLIC;
CREATE TRIGGER guard_ride_route BEFORE UPDATE ON mobility.rides
 FOR EACH ROW EXECUTE FUNCTION mobility.guard_ride_route();
