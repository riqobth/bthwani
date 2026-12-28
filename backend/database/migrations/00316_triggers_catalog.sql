-- +goose Up
CREATE TRIGGER immutable_offer_allergen_declarations BEFORE UPDATE OR DELETE ON catalog.offer_allergen_declarations
 FOR EACH ROW EXECUTE FUNCTION catalog.preserve_offer_allergens();
CREATE TRIGGER advance_allergen_offer_identity BEFORE UPDATE OF store_id,sku_id,stock_id,unit ON catalog.store_items
 FOR EACH ROW EXECUTE FUNCTION catalog.advance_allergen_offer_identity();
CREATE TRIGGER advance_allergen_sku_identity AFTER UPDATE OF store_id,variant_id ON catalog.store_skus
 FOR EACH ROW EXECUTE FUNCTION catalog.advance_allergen_sku_identity();
CREATE TRIGGER advance_allergen_variant_identity AFTER UPDATE OF product_id ON catalog.variants
 FOR EACH ROW EXECUTE FUNCTION catalog.advance_allergen_variant_identity();
