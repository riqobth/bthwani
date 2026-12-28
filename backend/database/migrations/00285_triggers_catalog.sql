-- +goose Up
CREATE TRIGGER offer_alert_item AFTER UPDATE OF available,stock_id,sku_id,price_minor,currency ON catalog.store_items
 FOR EACH ROW EXECUTE FUNCTION notifications.observe_offer_stock();
