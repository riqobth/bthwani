-- +goose Up
CREATE TRIGGER observe_public_store_offers AFTER UPDATE OF stage ON merchants.store_drafts
 FOR EACH ROW EXECUTE FUNCTION catalog.observe_public_offer();
CREATE TRIGGER observe_active_merchant_offers AFTER UPDATE OF state ON merchants.merchants
 FOR EACH ROW EXECUTE FUNCTION catalog.observe_public_offer();
CREATE TRIGGER observe_pickup_offer_visibility AFTER UPDATE OF pickup_enabled ON merchants.store_availability
 FOR EACH ROW EXECUTE FUNCTION catalog.observe_public_offer();
CREATE TRIGGER observe_branch_offer_visibility AFTER UPDATE OF enabled,pickup_public,service_area_id ON merchants.store_branches
 FOR EACH ROW EXECUTE FUNCTION catalog.observe_public_offer();
