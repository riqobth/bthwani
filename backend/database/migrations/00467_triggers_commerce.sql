-- +goose Up
CREATE TRIGGER returned_order_safety_release BEFORE INSERT ON commerce.order_safety_commands
 FOR EACH ROW EXECUTE FUNCTION commerce.guard_returned_order_safety_release();
