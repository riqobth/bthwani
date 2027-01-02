-- +goose Up
CREATE TRIGGER parcel_payment_lifecycle AFTER UPDATE ON logistics.parcel_requests
 FOR EACH ROW EXECUTE FUNCTION finance.handle_parcel_payment();
