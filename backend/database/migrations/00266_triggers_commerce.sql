-- +goose Up

CREATE TRIGGER capture_order_pack_measurement AFTER INSERT ON commerce.order_items FOR EACH ROW EXECUTE FUNCTION commerce.capture_order_pack_measurement();

CREATE TRIGGER enforce_store_city_hours BEFORE INSERT ON commerce.orders FOR EACH ROW EXECUTE FUNCTION commerce.enforce_store_city_hours();

CREATE TRIGGER enqueue_order_message AFTER INSERT ON commerce.order_messages FOR EACH ROW EXECUTE FUNCTION notifications.enqueue_order_message();

CREATE TRIGGER immutable_measured_return_receipt BEFORE DELETE OR UPDATE ON commerce.measured_return_receipts FOR EACH ROW EXECUTE FUNCTION commerce.preserve_measured_evidence();

CREATE TRIGGER immutable_order_measured_quantity BEFORE DELETE OR UPDATE ON commerce.order_measured_quantities FOR EACH ROW EXECUTE FUNCTION commerce.preserve_measured_evidence();

CREATE TRIGGER release_coupon_after_order_close AFTER UPDATE OF status ON commerce.orders FOR EACH ROW WHEN (((new.status = ANY (ARRAY['cancelled'::text, 'rejected'::text])) AND (old.status IS DISTINCT FROM new.status))) EXECUTE FUNCTION commerce.release_coupon_on_order_close();
