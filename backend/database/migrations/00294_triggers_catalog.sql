-- +goose Up
CREATE TRIGGER observe_public_offer AFTER INSERT OR UPDATE OF available,stock_id,sku_id ON catalog.store_items
 FOR EACH ROW EXECUTE FUNCTION catalog.observe_public_offer();
CREATE CONSTRAINT TRIGGER flush_offer_publications AFTER INSERT ON catalog.offer_publication_signals
 DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION catalog.flush_offer_publications();
CREATE TRIGGER queue_store_offer AFTER INSERT ON catalog.offer_publications
 FOR EACH ROW WHEN (NEW.first_public_at IS NOT NULL) EXECUTE FUNCTION notifications.queue_store_offer();
