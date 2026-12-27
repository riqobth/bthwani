-- +goose Up
CREATE TRIGGER advance_variable_offer_terms AFTER UPDATE OF price_minor, currency, available, unit ON catalog.store_items FOR EACH ROW EXECUTE FUNCTION catalog.advance_variable_offer_terms();

CREATE TRIGGER catalogue_variant_scope BEFORE INSERT OR UPDATE OF product_id, scope_store_id ON catalog.shared_variants FOR EACH ROW EXECUTE FUNCTION catalog.set_variant_scope();

CREATE TRIGGER immutable_variable_offer_update BEFORE DELETE OR UPDATE ON catalog.variable_offer_update_receipts FOR EACH ROW EXECUTE FUNCTION commerce.preserve_measured_evidence();

CREATE TRIGGER capture_order_pack_measurement AFTER INSERT ON commerce.order_items FOR EACH ROW EXECUTE FUNCTION commerce.capture_order_pack_measurement();

CREATE TRIGGER enforce_store_city_hours BEFORE INSERT ON commerce.orders FOR EACH ROW EXECUTE FUNCTION commerce.enforce_store_city_hours();

CREATE TRIGGER enqueue_order_message AFTER INSERT ON commerce.order_messages FOR EACH ROW EXECUTE FUNCTION notifications.enqueue_order_message();

CREATE TRIGGER immutable_measured_return_receipt BEFORE DELETE OR UPDATE ON commerce.measured_return_receipts FOR EACH ROW EXECUTE FUNCTION commerce.preserve_measured_evidence();

CREATE TRIGGER immutable_order_measured_quantity BEFORE DELETE OR UPDATE ON commerce.order_measured_quantities FOR EACH ROW EXECUTE FUNCTION commerce.preserve_measured_evidence();

CREATE TRIGGER release_coupon_after_order_close AFTER UPDATE OF status ON commerce.orders FOR EACH ROW WHEN (((new.status = ANY (ARRAY['cancelled'::text, 'rejected'::text])) AND (old.status IS DISTINCT FROM new.status))) EXECUTE FUNCTION commerce.release_coupon_on_order_close();

CREATE TRIGGER capture_purchase_kind BEFORE INSERT ON inventory.purchase_orders FOR EACH ROW EXECUTE FUNCTION inventory.capture_purchase_kind();

CREATE TRIGGER direct_transfer_lots AFTER INSERT ON inventory.movements FOR EACH ROW EXECUTE FUNCTION inventory.transfer_stock_lots();

CREATE TRIGGER fence_changed_reservation_lots AFTER UPDATE OF lots ON inventory.reservation_lot_allocations FOR EACH ROW EXECUTE FUNCTION inventory.fence_changed_reservation_lots();

CREATE TRIGGER fixed_pack_unit_guard BEFORE UPDATE OF unit ON inventory.stock FOR EACH ROW EXECUTE FUNCTION inventory.guard_fixed_pack_unit();

CREATE TRIGGER guard_variable_sale_unit BEFORE UPDATE OF unit ON inventory.stock FOR EACH ROW EXECUTE FUNCTION inventory.guard_variable_sale_unit();

CREATE TRIGGER immutable_measured_receipt_lot BEFORE DELETE OR UPDATE ON inventory.measured_receipt_lots FOR EACH ROW EXECUTE FUNCTION commerce.preserve_measured_evidence();

CREATE TRIGGER immutable_variable_sale_unit BEFORE DELETE OR UPDATE ON inventory.variable_sale_units FOR EACH ROW EXECUTE FUNCTION commerce.preserve_measured_evidence();

CREATE TRIGGER measured_receipt_lot_balance AFTER INSERT ON inventory.measured_receipt_lots FOR EACH ROW EXECUTE FUNCTION inventory.record_received_lot();

CREATE TRIGGER preserve_purchase_identity BEFORE UPDATE ON inventory.purchase_orders FOR EACH ROW EXECUTE FUNCTION inventory.preserve_purchase_identity();

CREATE TRIGGER purchase_receipt_lot_balance AFTER INSERT ON inventory.purchase_receipt_lots FOR EACH ROW EXECUTE FUNCTION inventory.record_received_lot();

CREATE TRIGGER purchase_unit_epoch BEFORE INSERT ON inventory.purchase_orders FOR EACH ROW EXECUTE FUNCTION inventory.capture_purchase_unit_epoch();

CREATE TRIGGER reservation_lot_allocation AFTER INSERT OR UPDATE OF state ON inventory.reservations FOR EACH ROW EXECUTE FUNCTION inventory.allocate_reservation_lots();

CREATE TRIGGER shipment_lot_allocation AFTER INSERT ON inventory.stock_shipment_events FOR EACH ROW EXECUTE FUNCTION inventory.shipment_stock_lots();

CREATE TRIGGER stock_lot_recount_guard AFTER INSERT ON inventory.movements FOR EACH ROW EXECUTE FUNCTION inventory.check_lot_recount();

CREATE TRIGGER stock_shipment_unit_guard BEFORE UPDATE OF unit ON inventory.stock FOR EACH ROW EXECUTE FUNCTION inventory.protect_shipment_unit();

CREATE TRIGGER validate_variable_sale_unit BEFORE INSERT ON inventory.variable_sale_units FOR EACH ROW EXECUTE FUNCTION inventory.validate_variable_sale_unit();

CREATE TRIGGER clear_store_discovery_location AFTER UPDATE OF revision, stage, city, address ON merchants.store_drafts FOR EACH ROW EXECUTE FUNCTION merchants.clear_store_discovery_location();

CREATE TRIGGER store_availability_init AFTER INSERT ON merchants.stores FOR EACH ROW EXECUTE FUNCTION merchants.ensure_store_availability();

CREATE TRIGGER guard_shopping_custody BEFORE UPDATE OF state ON shopping.requests FOR EACH ROW EXECUTE FUNCTION fulfillment.guard_shopping_custody();
