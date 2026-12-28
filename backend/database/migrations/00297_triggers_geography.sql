-- +goose Up
CREATE TRIGGER observe_city_offer_visibility AFTER UPDATE OF active ON geography.cities
 FOR EACH ROW EXECUTE FUNCTION catalog.observe_public_offer();
CREATE TRIGGER observe_area_offer_visibility AFTER UPDATE OF active,city_id ON geography.service_areas
 FOR EACH ROW EXECUTE FUNCTION catalog.observe_public_offer();
