-- +goose Up
CREATE TRIGGER reservation_state_notification_trigger
    AFTER INSERT OR UPDATE OF state ON reservations.reservations
    FOR EACH ROW EXECUTE FUNCTION notifications.on_reservation_state_change();
