-- +goose Up
CREATE CONSTRAINT TRIGGER flush_reorder_signals AFTER INSERT ON notifications.reorder_signals
 DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION notifications.flush_reorder_signals();
