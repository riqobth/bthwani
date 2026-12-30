-- +goose Up
CREATE TRIGGER publish_integration_order_event
 AFTER INSERT OR UPDATE OF status ON commerce.orders
 FOR EACH ROW EXECUTE FUNCTION commerce.publish_integration_order_event();
