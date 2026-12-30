-- +goose Up
CREATE TRIGGER immutable_order_quantity_allocations BEFORE UPDATE OR DELETE ON promotions.order_quantity_allocations
 FOR EACH ROW EXECUTE FUNCTION promotions.guard_quantity_terms();
