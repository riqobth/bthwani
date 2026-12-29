-- +goose Up
CREATE TRIGGER immutable_order_safety_escalation BEFORE UPDATE OR DELETE ON support.order_safety_escalations
 FOR EACH ROW EXECUTE FUNCTION support.preserve_order_safety_evidence();
CREATE TRIGGER immutable_order_safety_resolution BEFORE UPDATE OR DELETE ON support.order_safety_resolutions
 FOR EACH ROW EXECUTE FUNCTION support.preserve_order_safety_evidence();
