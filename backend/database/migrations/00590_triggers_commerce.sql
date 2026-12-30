-- +goose Up
CREATE TRIGGER serialize_first_order_completion BEFORE UPDATE OF status ON commerce.orders
 FOR EACH ROW EXECUTE FUNCTION commerce.serialize_first_order_completion();
