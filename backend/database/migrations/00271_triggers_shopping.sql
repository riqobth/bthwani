-- +goose Up

CREATE TRIGGER guard_shopping_custody BEFORE UPDATE OF state ON shopping.requests FOR EACH ROW EXECUTE FUNCTION fulfillment.guard_shopping_custody();
