-- +goose Up
CREATE TRIGGER immutable_order_attention_policy BEFORE UPDATE OR DELETE ON commerce.order_attention_policies
 FOR EACH ROW EXECUTE FUNCTION commerce.keep_order_attention_policy();

CREATE TRIGGER capture_order_attention_insert AFTER INSERT ON commerce.orders
 FOR EACH ROW EXECUTE FUNCTION commerce.capture_order_attention();
CREATE TRIGGER capture_order_attention_ready AFTER UPDATE OF status ON commerce.orders
 FOR EACH ROW WHEN (OLD.status IS DISTINCT FROM NEW.status) EXECUTE FUNCTION commerce.capture_order_attention();
