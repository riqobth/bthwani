-- +goose Up
CREATE TRIGGER observe_reorder_offer AFTER INSERT OR UPDATE OF store_id,stock_id OR DELETE ON catalog.store_items
 FOR EACH ROW EXECUTE FUNCTION catalog.observe_reorder_offer();
