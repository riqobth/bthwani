-- +goose Up

CREATE TRIGGER guard_vehicle_assignment_task BEFORE INSERT OR UPDATE OF status, captain_person_id, reservation_id ON mobility.rides FOR EACH ROW EXECUTE FUNCTION fulfillment.guard_vehicle_assignment_task();
