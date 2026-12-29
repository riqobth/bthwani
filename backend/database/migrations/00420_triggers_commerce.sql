-- +goose Up
CREATE TRIGGER immutable_delivery_threshold_evidence BEFORE UPDATE OR DELETE
 ON commerce.order_delivery_threshold_evidence FOR EACH ROW EXECUTE FUNCTION commerce.preserve_delivery_threshold_evidence();
