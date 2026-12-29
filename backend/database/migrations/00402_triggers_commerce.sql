-- +goose Up
CREATE TRIGGER immutable_order_item_removal_proposal BEFORE UPDATE OR DELETE ON commerce.order_item_removal_proposals
 FOR EACH ROW EXECUTE FUNCTION commerce.keep_order_item_removal_evidence();
CREATE TRIGGER immutable_order_item_removal_decision BEFORE UPDATE OR DELETE ON commerce.order_item_removal_decisions
 FOR EACH ROW EXECUTE FUNCTION commerce.keep_order_item_removal_evidence();
