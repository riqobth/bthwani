-- +goose Up
CREATE TRIGGER guard_unsafe_order_transition BEFORE UPDATE OF status ON commerce.orders
 FOR EACH ROW EXECUTE FUNCTION inventory.guard_unsafe_order_transition();
