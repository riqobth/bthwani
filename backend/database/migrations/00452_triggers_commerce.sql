-- +goose Up
CREATE TRIGGER immutable_order_safety_command BEFORE UPDATE OR DELETE ON commerce.order_safety_commands
 FOR EACH ROW EXECUTE FUNCTION commerce.order_safety_immutable();
CREATE TRIGGER order_safety_progress BEFORE UPDATE OF status ON commerce.orders
 FOR EACH ROW EXECUTE FUNCTION commerce.guard_order_safety_progress();
