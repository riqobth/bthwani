-- +goose Up
CREATE TRIGGER immutable_order_item_removal_adjustment
 BEFORE UPDATE OR DELETE ON inventory.order_item_removal_adjustments
 FOR EACH ROW EXECUTE FUNCTION inventory.preserve_measurement_evidence();
