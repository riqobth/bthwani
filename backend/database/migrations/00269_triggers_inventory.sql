-- +goose Up

CREATE TRIGGER capture_purchase_kind BEFORE INSERT ON inventory.purchase_orders FOR EACH ROW EXECUTE FUNCTION inventory.capture_purchase_kind();

CREATE TRIGGER direct_transfer_lots AFTER INSERT ON inventory.movements FOR EACH ROW EXECUTE FUNCTION inventory.transfer_stock_lots();

CREATE TRIGGER fence_changed_reservation_lots AFTER UPDATE OF lots ON inventory.reservation_lot_allocations FOR EACH ROW EXECUTE FUNCTION inventory.fence_changed_reservation_lots();

CREATE TRIGGER fixed_pack_unit_guard BEFORE UPDATE OF unit ON inventory.stock FOR EACH ROW EXECUTE FUNCTION inventory.guard_fixed_pack_unit();

CREATE TRIGGER guard_variable_sale_unit BEFORE UPDATE OF unit ON inventory.stock FOR EACH ROW EXECUTE FUNCTION inventory.guard_variable_sale_unit();

CREATE TRIGGER immutable_measured_receipt_lot BEFORE DELETE OR UPDATE ON inventory.measured_receipt_lots FOR EACH ROW EXECUTE FUNCTION inventory.preserve_measurement_evidence();

CREATE TRIGGER immutable_variable_sale_unit BEFORE DELETE OR UPDATE ON inventory.variable_sale_units FOR EACH ROW EXECUTE FUNCTION inventory.preserve_measurement_evidence();

CREATE TRIGGER measured_receipt_lot_balance AFTER INSERT ON inventory.measured_receipt_lots FOR EACH ROW EXECUTE FUNCTION inventory.record_received_lot();

CREATE TRIGGER preserve_purchase_identity BEFORE UPDATE ON inventory.purchase_orders FOR EACH ROW EXECUTE FUNCTION inventory.preserve_purchase_identity();

CREATE TRIGGER purchase_receipt_lot_balance AFTER INSERT ON inventory.purchase_receipt_lots FOR EACH ROW EXECUTE FUNCTION inventory.record_received_lot();

CREATE TRIGGER purchase_unit_epoch BEFORE INSERT ON inventory.purchase_orders FOR EACH ROW EXECUTE FUNCTION inventory.capture_purchase_unit_epoch();

CREATE TRIGGER reservation_lot_allocation AFTER INSERT OR UPDATE OF state ON inventory.reservations FOR EACH ROW EXECUTE FUNCTION inventory.allocate_reservation_lots();

CREATE TRIGGER shipment_lot_allocation AFTER INSERT ON inventory.stock_shipment_events FOR EACH ROW EXECUTE FUNCTION inventory.shipment_stock_lots();

CREATE TRIGGER stock_lot_recount_guard AFTER INSERT ON inventory.movements FOR EACH ROW EXECUTE FUNCTION inventory.check_lot_recount();

CREATE TRIGGER stock_shipment_unit_guard BEFORE UPDATE OF unit ON inventory.stock FOR EACH ROW EXECUTE FUNCTION inventory.protect_shipment_unit();

CREATE TRIGGER validate_variable_sale_unit BEFORE INSERT ON inventory.variable_sale_units FOR EACH ROW EXECUTE FUNCTION inventory.validate_variable_sale_unit();
