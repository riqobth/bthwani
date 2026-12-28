-- +goose Up
CREATE TRIGGER observe_reorder_stock AFTER UPDATE OF available_qty,unit OR DELETE ON inventory.stock
 FOR EACH ROW EXECUTE FUNCTION inventory.observe_reorder_stock();

CREATE TRIGGER observe_reorder_threshold AFTER INSERT OR UPDATE OR DELETE ON inventory.reorder_thresholds
 FOR EACH ROW EXECUTE FUNCTION inventory.observe_reorder_threshold();
