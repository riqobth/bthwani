-- +goose Up
CREATE TRIGGER guard_shopping_group_payment BEFORE INSERT ON fulfillment.shopping_group_items
 FOR EACH ROW EXECUTE FUNCTION finance.guard_shopping_group_payment();
