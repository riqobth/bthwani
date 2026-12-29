-- +goose Up
CREATE TRIGGER order_safety_item_proposal BEFORE INSERT ON commerce.order_item_removal_proposals
 FOR EACH ROW EXECUTE FUNCTION commerce.guard_order_safety_item_change();
CREATE TRIGGER order_safety_item_decision BEFORE INSERT ON commerce.order_item_removal_decisions
 FOR EACH ROW EXECUTE FUNCTION commerce.guard_order_safety_item_change();
