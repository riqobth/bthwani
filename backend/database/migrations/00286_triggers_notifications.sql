-- +goose Up
CREATE CONSTRAINT TRIGGER flush_offer_alert_signals AFTER INSERT ON notifications.offer_alert_signals
 DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION notifications.flush_offer_alert_signals();
