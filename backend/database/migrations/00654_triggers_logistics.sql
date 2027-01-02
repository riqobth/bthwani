-- +goose Up
DROP TRIGGER validate_parcel_policy_transition ON logistics.parcel_requests;
CREATE TRIGGER validate_parcel_policy_transition
  BEFORE UPDATE OF status, parcel_policy_version, item_type, size_class, weight_grams, fragile
  ON logistics.parcel_requests FOR EACH ROW EXECUTE FUNCTION logistics.check_parcel_policy();

-- +goose Down
-- The development migration stream is rebuilt from source when needed.
