-- +goose Up
CREATE TRIGGER immutable_delivery_base_fee BEFORE UPDATE OR DELETE
 ON commerce.order_delivery_base_fees FOR EACH ROW EXECUTE FUNCTION commerce.preserve_delivery_base_fee();
