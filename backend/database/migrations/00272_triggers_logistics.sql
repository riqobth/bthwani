-- +goose Up

CREATE TRIGGER guard_vehicle_assignment_task BEFORE INSERT OR UPDATE OF status, captain_person_id, reservation_id ON logistics.parcel_requests FOR EACH ROW EXECUTE FUNCTION fulfillment.guard_vehicle_assignment_task();

CREATE TRIGGER preserve_parcel_policy_version BEFORE DELETE OR UPDATE ON logistics.parcel_policy_versions FOR EACH ROW EXECUTE FUNCTION logistics.keep_parcel_policy_version();

CREATE TRIGGER rotate_parcel_handoff BEFORE UPDATE OF status ON logistics.parcel_requests FOR EACH ROW WHEN ((old.status <> new.status)) EXECUTE FUNCTION logistics.rotate_parcel_handoff();

CREATE TRIGGER snapshot_parcel_policy BEFORE INSERT ON logistics.parcel_requests FOR EACH ROW EXECUTE FUNCTION logistics.snapshot_parcel_policy();

CREATE TRIGGER validate_new_parcel_policy AFTER INSERT ON logistics.parcel_requests FOR EACH ROW EXECUTE FUNCTION logistics.check_parcel_policy();

CREATE TRIGGER validate_parcel_policy_transition BEFORE UPDATE OF status, parcel_policy_version, item_type, size_class, weight_grams ON logistics.parcel_requests FOR EACH ROW EXECUTE FUNCTION logistics.check_parcel_policy();
