-- +goose Up
-- A status change alone cannot restore promotion funding. The cancellation
-- command restores it after the confirmed financial effect in the same transaction.
DROP TRIGGER release_coupon_after_order_close ON commerce.orders;
DROP FUNCTION commerce.release_coupon_on_order_close();
CREATE TRIGGER immutable_order_cancellation_decision BEFORE UPDATE OR DELETE ON commerce.order_cancellation_decisions
 FOR EACH ROW EXECUTE FUNCTION commerce.keep_order_cancellation_evidence();
