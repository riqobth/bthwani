-- +goose Up
CREATE TRIGGER offer_price_terms AFTER UPDATE OF currency,unit,stock_id ON catalog.store_items
 FOR EACH ROW EXECUTE FUNCTION notifications.observe_offer_price_terms();
DROP TRIGGER offer_alert_item ON catalog.store_items;
CREATE TRIGGER offer_alert_item AFTER UPDATE OF available,stock_id,sku_id,price_minor,currency,unit ON catalog.store_items
 FOR EACH ROW EXECUTE FUNCTION notifications.observe_offer_stock();
