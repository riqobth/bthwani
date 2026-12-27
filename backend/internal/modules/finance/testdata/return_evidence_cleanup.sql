-- Remove only the isolated contract fixture before the dump/restore check.
SET session_replication_role=replica;
DELETE FROM commerce.measured_return_receipts WHERE order_id=900002;
DELETE FROM commerce.order_measured_quantities WHERE order_id=900002;
DELETE FROM commerce.return_inspections WHERE order_id IN (900001,900002);
DELETE FROM commerce.after_delivery_reviews WHERE order_id IN (900001,900002);
DELETE FROM commerce.order_items WHERE order_id IN (900001,900002);
DELETE FROM commerce.orders WHERE id IN (900001,900002);
DELETE FROM operators.operators WHERE id=900001;
DELETE FROM identity.identity_links WHERE person_id=900001;
