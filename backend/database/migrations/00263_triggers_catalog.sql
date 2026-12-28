-- +goose Up

CREATE TRIGGER advance_variable_offer_terms AFTER UPDATE OF price_minor, currency, available, unit ON catalog.store_items FOR EACH ROW EXECUTE FUNCTION catalog.advance_variable_offer_terms();

CREATE TRIGGER immutable_variable_offer_update BEFORE DELETE OR UPDATE ON catalog.variable_offer_update_receipts FOR EACH ROW EXECUTE FUNCTION catalog.preserve_offer_update_receipt();

CREATE TRIGGER guard_store_sku_scope BEFORE INSERT OR UPDATE OF variant_id,store_id ON catalog.store_skus FOR EACH ROW EXECUTE FUNCTION catalog.guard_store_sku_scope();
