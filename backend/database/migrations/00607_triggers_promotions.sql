-- +goose Up
CREATE TRIGGER immutable_synthetic_delivery_plan BEFORE UPDATE OR DELETE ON promotions.synthetic_delivery_plan_versions
 FOR EACH ROW EXECUTE FUNCTION promotions.keep_synthetic_delivery_evidence();
CREATE TRIGGER immutable_synthetic_delivery_stores BEFORE UPDATE OR DELETE ON promotions.synthetic_delivery_plan_stores
 FOR EACH ROW EXECUTE FUNCTION promotions.keep_synthetic_delivery_evidence();
CREATE TRIGGER immutable_synthetic_delivery_subscription BEFORE UPDATE OR DELETE ON promotions.synthetic_delivery_subscriptions
 FOR EACH ROW EXECUTE FUNCTION promotions.keep_synthetic_delivery_evidence();
CREATE TRIGGER immutable_synthetic_delivery_cancellation BEFORE UPDATE OR DELETE ON promotions.synthetic_delivery_cancellations
 FOR EACH ROW EXECUTE FUNCTION promotions.keep_synthetic_delivery_evidence();
CREATE TRIGGER immutable_synthetic_delivery_command BEFORE UPDATE OR DELETE ON promotions.synthetic_delivery_commands
 FOR EACH ROW EXECUTE FUNCTION promotions.keep_synthetic_delivery_evidence();
