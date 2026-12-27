-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION notifications.can_receive(device notifications.android_devices, message commerce.order_messages) RETURNS boolean
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT device.updated_at>statement_timestamp()-interval '30 days' AND CASE WHEN message.sender_role='merchant' AND device.role_name='customer' THEN
      EXISTS(SELECT 1 FROM commerce.orders o WHERE o.id=message.order_id AND o.customer_person_id=device.person_id)
    WHEN message.sender_role='customer' AND device.role_name='merchant' THEN
      EXISTS(SELECT 1 FROM commerce.orders o
        JOIN merchants.store_owners so ON so.store_id=o.store_id
        JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
        JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
        WHERE o.id=message.order_id AND m.person_id=device.person_id)
    ELSE false END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.can_receive(device notifications.android_devices, message commerce.order_messages) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.can_receive_offer(device notifications.android_devices, target bigint, expires timestamp with time zone) RETURNS boolean
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT device.role_name='captain' AND device.updated_at>statement_timestamp()-interval '30 days'
      AND expires>statement_timestamp() AND EXISTS(
        SELECT 1 FROM fulfillment.captain_tasks t
        JOIN identity.identity_links l ON l.provider_subject=t.provider_subject
        JOIN fulfillment.deliveries d ON d.order_id=t.order_id
        WHERE l.person_id=device.person_id AND t.order_id=target AND t.stage='offered'
          AND d.offer_expires_at=expires);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.can_receive_offer(device notifications.android_devices, target bigint, expires timestamp with time zone) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.delivery_arrival_mode(target bigint, moment timestamp with time zone) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce((
  SELECT CASE WHEN b.quiet_start IS NOT NULL AND
    CASE WHEN b.quiet_start<b.quiet_end THEN m.minute>=b.quiet_start AND m.minute<b.quiet_end
         ELSE m.minute>=b.quiet_start OR m.minute<b.quiet_end END
    THEN 'silent' ELSE coalesce(b.mode,'sound') END
  FROM commerce.order_saved_addresses s
  JOIN commerce.orders o ON o.id=s.order_id
  JOIN geography.customer_addresses a ON a.id=s.address_id AND a.person_id=o.customer_person_id
    AND a.service_area_id=o.delivery_service_area_id AND a.address=o.delivery_address
  LEFT JOIN notifications.address_arrival_bells b ON b.address_id=a.id
  CROSS JOIN LATERAL (SELECT extract(hour FROM moment AT TIME ZONE 'Asia/Aden')::integer*60+
    extract(minute FROM moment AT TIME ZONE 'Asia/Aden')::integer AS minute) m
  WHERE s.order_id=target
 ),CASE WHEN EXISTS(SELECT FROM commerce.order_saved_addresses WHERE order_id=target) THEN 'silent' ELSE 'sound' END);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.delivery_arrival_mode(target bigint, moment timestamp with time zone) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.enqueue_captain_offer() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF NEW.stage='offered' AND (TG_OP='INSERT' OR OLD.offer_expires_at IS DISTINCT FROM NEW.offer_expires_at) THEN
      INSERT INTO notifications.order_push_queue(installation_id,offer_order_id,offer_expires_at)
        SELECT d.installation_id,NEW.order_id,NEW.offer_expires_at FROM notifications.android_devices d
        WHERE notifications.can_receive_offer(d,NEW.order_id,NEW.offer_expires_at)
        ON CONFLICT DO NOTHING;
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.enqueue_captain_offer() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.enqueue_order_message() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    INSERT INTO notifications.order_push_queue(installation_id,message_id)
      SELECT d.installation_id,NEW.id FROM notifications.android_devices d
      WHERE notifications.can_receive(d,NEW);
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.enqueue_order_message() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.valid_role(person bigint, role_name text) RETURNS boolean
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT CASE role_name
      WHEN 'customer' THEN EXISTS(SELECT 1 FROM identity.people p WHERE p.id=person)
      WHEN 'merchant' THEN EXISTS(SELECT 1 FROM merchants.merchants m WHERE m.person_id=person AND m.state='active')
      WHEN 'captain' THEN EXISTS(SELECT 1 FROM fulfillment.captains c WHERE c.person_id=person AND c.active)
      ELSE false END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.valid_role(person bigint, role_name text) FROM PUBLIC;
