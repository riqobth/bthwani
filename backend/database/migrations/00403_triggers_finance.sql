-- +goose Up
CREATE TRIGGER keep_order_item_adjustment BEFORE UPDATE OR DELETE ON finance.order_item_adjustments
 FOR EACH ROW EXECUTE FUNCTION commerce.keep_order_item_removal_evidence();
