-- +goose Up
CREATE TRIGGER offer_price_measure AFTER INSERT ON inventory.variable_sale_units
 FOR EACH ROW EXECUTE FUNCTION notifications.observe_offer_price_terms();
CREATE TRIGGER offer_price_fixed_pack AFTER INSERT ON inventory.fixed_sale_packs
 FOR EACH ROW EXECUTE FUNCTION notifications.observe_offer_price_terms();
