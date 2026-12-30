-- +goose Up
CREATE TRIGGER immutable_order_delivery_reschedule_proposal
    BEFORE UPDATE OR DELETE ON commerce.order_delivery_reschedule_proposals
    FOR EACH ROW EXECUTE FUNCTION commerce.keep_delivery_reschedule_evidence();
CREATE TRIGGER immutable_order_delivery_reschedule_coordination
    BEFORE UPDATE OR DELETE ON commerce.order_delivery_reschedule_coordinations
    FOR EACH ROW EXECUTE FUNCTION commerce.keep_delivery_reschedule_evidence();
CREATE TRIGGER immutable_order_delivery_reschedule_decision
    BEFORE UPDATE OR DELETE ON commerce.order_delivery_reschedule_decisions
    FOR EACH ROW EXECUTE FUNCTION commerce.keep_delivery_reschedule_evidence();
