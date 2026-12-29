-- +goose Up
CREATE TRIGGER order_safety_item_replacement BEFORE INSERT ON inventory.expired_hold_replacements
 FOR EACH ROW EXECUTE FUNCTION commerce.guard_order_safety_item_change();
