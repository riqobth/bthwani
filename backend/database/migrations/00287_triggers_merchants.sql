-- +goose Up
-- Observe visibility changes before later stock changes can use that visibility.
CREATE TRIGGER offer_alert_branch AFTER UPDATE OF enabled,pickup_public ON merchants.store_branches
 FOR EACH ROW EXECUTE FUNCTION notifications.observe_offer_branch();
