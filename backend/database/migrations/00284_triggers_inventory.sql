-- +goose Up
-- Record affected offers during the write. The signal is finalized at commit.
CREATE TRIGGER offer_alert_stock AFTER INSERT OR UPDATE OR DELETE ON inventory.stock
 FOR EACH ROW EXECUTE FUNCTION notifications.observe_offer_stock();
CREATE TRIGGER offer_alert_lot AFTER INSERT OR UPDATE OR DELETE ON inventory.stock_lot_balances
 FOR EACH ROW EXECUTE FUNCTION notifications.observe_offer_stock();
