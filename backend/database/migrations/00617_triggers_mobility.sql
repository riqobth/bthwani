-- +goose Up
CREATE TRIGGER invalidate_ride_tracking AFTER UPDATE OF pickup_address,dropoff_address,customer_person_id,status,captain_person_id
 ON mobility.rides FOR EACH ROW EXECUTE FUNCTION mobility.invalidate_ride_tracking();
