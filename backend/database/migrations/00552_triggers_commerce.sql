-- +goose Up
CREATE TRIGGER capture_completed_loyalty
    AFTER UPDATE OF status ON commerce.orders
    FOR EACH ROW WHEN (NEW.status='completed' AND OLD.status IS DISTINCT FROM NEW.status)
    EXECUTE FUNCTION promotions.on_order_completed_loyalty();
