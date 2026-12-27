-- +goose Up
CREATE TRIGGER capture_captain_pay_event AFTER INSERT ON fulfillment.events FOR EACH ROW EXECUTE FUNCTION finance.capture_captain_pay_event();

CREATE TRIGGER capture_pickup_location AFTER INSERT ON fulfillment.deliveries FOR EACH ROW EXECUTE FUNCTION fulfillment.capture_pickup_location();

CREATE TRIGGER clear_finished_location AFTER UPDATE OF stage, captain_id ON fulfillment.deliveries FOR EACH ROW EXECUTE FUNCTION fulfillment.clear_finished_location();

CREATE TRIGGER enqueue_captain_offer AFTER INSERT OR UPDATE OF stage, offer_expires_at ON fulfillment.deliveries FOR EACH ROW EXECUTE FUNCTION notifications.enqueue_captain_offer();

CREATE TRIGGER fence_suspended_location BEFORE UPDATE OF active ON fulfillment.captains FOR EACH ROW EXECUTE FUNCTION fulfillment.fence_suspended_location();

CREATE TRIGGER guard_captain_assignment BEFORE INSERT OR UPDATE OF captain_id, stage, assignment_fenced ON fulfillment.deliveries FOR EACH ROW EXECUTE FUNCTION fulfillment.guard_captain_assignment();

CREATE TRIGGER guard_expired_delivery_pickup BEFORE UPDATE OF stage ON fulfillment.deliveries FOR EACH ROW EXECUTE FUNCTION inventory.guard_expired_delivery_pickup();

CREATE TRIGGER guard_reserved_vehicle_identity BEFORE UPDATE OF vehicle_type, plate_number, make_model ON fulfillment.registered_vehicles FOR EACH ROW EXECUTE FUNCTION fulfillment.guard_reserved_vehicle_identity();

CREATE TRIGGER guard_vehicle_assignment_task BEFORE INSERT OR UPDATE OF stage, captain_id, reservation_id ON fulfillment.deliveries FOR EACH ROW EXECUTE FUNCTION fulfillment.guard_vehicle_assignment_task();

CREATE TRIGGER invalidate_vehicle_document_reviews AFTER UPDATE OF vehicle_type, plate_number, make_model ON fulfillment.captain_vehicles FOR EACH ROW EXECUTE FUNCTION fulfillment.invalidate_vehicle_document_reviews();

CREATE TRIGGER lock_delivery_stock_for_count BEFORE UPDATE OF stage ON fulfillment.deliveries FOR EACH ROW EXECUTE FUNCTION inventory.lock_delivery_stock_for_count();

CREATE TRIGGER rotate_proof BEFORE UPDATE OF stage ON fulfillment.deliveries FOR EACH ROW WHEN ((old.stage <> new.stage)) EXECUTE FUNCTION fulfillment.rotate_proof();

CREATE TRIGGER sync_legacy_vehicle_registry AFTER INSERT OR UPDATE ON fulfillment.captain_vehicles FOR EACH ROW EXECUTE FUNCTION fulfillment.sync_legacy_vehicle_registry();

CREATE TRIGGER vehicle_registry_snapshot AFTER INSERT OR UPDATE ON fulfillment.registered_vehicles FOR EACH ROW EXECUTE FUNCTION fulfillment.vehicle_registry_snapshot();

CREATE TRIGGER guard_vehicle_assignment_task BEFORE INSERT OR UPDATE OF status, captain_person_id, reservation_id ON logistics.parcel_requests FOR EACH ROW EXECUTE FUNCTION fulfillment.guard_vehicle_assignment_task();

CREATE TRIGGER preserve_parcel_policy_version BEFORE DELETE OR UPDATE ON logistics.parcel_policy_versions FOR EACH ROW EXECUTE FUNCTION logistics.keep_parcel_policy_version();

CREATE TRIGGER rotate_parcel_handoff BEFORE UPDATE OF status ON logistics.parcel_requests FOR EACH ROW WHEN ((old.status <> new.status)) EXECUTE FUNCTION logistics.rotate_parcel_handoff();

CREATE TRIGGER snapshot_parcel_policy BEFORE INSERT ON logistics.parcel_requests FOR EACH ROW EXECUTE FUNCTION logistics.snapshot_parcel_policy();

CREATE TRIGGER validate_new_parcel_policy AFTER INSERT ON logistics.parcel_requests FOR EACH ROW EXECUTE FUNCTION logistics.check_parcel_policy();

CREATE TRIGGER validate_parcel_policy_transition BEFORE UPDATE OF status, parcel_policy_version, item_type, size_class, weight_grams ON logistics.parcel_requests FOR EACH ROW EXECUTE FUNCTION logistics.check_parcel_policy();

CREATE TRIGGER guard_vehicle_assignment_task BEFORE INSERT OR UPDATE OF status, captain_person_id, reservation_id ON mobility.rides FOR EACH ROW EXECUTE FUNCTION fulfillment.guard_vehicle_assignment_task();
