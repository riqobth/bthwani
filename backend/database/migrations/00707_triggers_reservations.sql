-- +goose Up
CREATE TRIGGER reservations_offers_ensure_resource
    BEFORE INSERT ON reservations.offers
    FOR EACH ROW EXECUTE FUNCTION reservations.ensure_offer_resource();
