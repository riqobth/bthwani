-- +goose Up
CREATE TRIGGER immutable_order_cancellation_policy BEFORE UPDATE OR DELETE ON commerce.order_cancellation_policies
 FOR EACH ROW EXECUTE FUNCTION commerce.keep_order_cancellation_evidence();
CREATE TRIGGER immutable_order_cancellation_snapshot BEFORE UPDATE OR DELETE ON commerce.order_cancellation_snapshots
 FOR EACH ROW EXECUTE FUNCTION commerce.keep_order_cancellation_evidence();
CREATE TRIGGER capture_order_cancellation_policy AFTER INSERT ON commerce.orders
 FOR EACH ROW EXECUTE FUNCTION commerce.capture_order_cancellation_policy();
