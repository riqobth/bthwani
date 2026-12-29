-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION notifications.can_receive(device notifications.android_devices,message commerce.order_messages) RETURNS boolean LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT device.updated_at>statement_timestamp()-interval '30 days' AND CASE
 WHEN message.inquiry_id IS NOT NULL AND message.sender_role='merchant' AND device.role_name='customer' THEN
  EXISTS(SELECT FROM commerce.store_inquiries i WHERE i.id=message.inquiry_id AND i.customer_id=device.person_id)
 WHEN message.inquiry_id IS NOT NULL AND message.sender_role='customer' AND device.role_name='merchant' THEN
  EXISTS(SELECT FROM commerce.store_inquiries i JOIN merchants.store_owners o ON o.store_id=i.store_id
   JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
   JOIN identity.store_access_grants g ON g.store_id=i.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
   WHERE i.id=message.inquiry_id AND m.person_id=device.person_id)
 WHEN message.inquiry_id IS NULL AND message.sender_role='merchant' AND device.role_name='customer' THEN
  EXISTS(SELECT FROM commerce.orders o WHERE o.id=message.order_id AND o.customer_person_id=device.person_id)
 WHEN message.inquiry_id IS NULL AND message.sender_role='customer' AND device.role_name='merchant' THEN
  EXISTS(SELECT FROM commerce.orders o JOIN merchants.store_owners so ON so.store_id=o.store_id
   JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
   JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
   WHERE o.id=message.order_id AND m.person_id=device.person_id)
 ELSE false END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.can_receive(device notifications.android_devices,message commerce.order_messages) FROM PUBLIC;
