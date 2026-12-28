-- +goose Up
CREATE TRIGGER guard_ride_scheduled_assignment BEFORE INSERT OR UPDATE OF captain_person_id ON mobility.rides
 FOR EACH ROW EXECUTE FUNCTION fulfillment.guard_scheduled_assignment();
