-- +goose Up
CREATE TRIGGER observe_stock_offer_visibility AFTER INSERT OR UPDATE OR DELETE ON inventory.stock
 FOR EACH ROW EXECUTE FUNCTION catalog.observe_public_offer();
CREATE TRIGGER observe_lot_offer_visibility AFTER INSERT OR UPDATE OR DELETE ON inventory.stock_lot_balances
 FOR EACH ROW EXECUTE FUNCTION catalog.observe_public_offer();
CREATE TRIGGER observe_measured_offer_visibility AFTER INSERT ON inventory.variable_sale_units
 FOR EACH ROW EXECUTE FUNCTION catalog.observe_public_offer();
