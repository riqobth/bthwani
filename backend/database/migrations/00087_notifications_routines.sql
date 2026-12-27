-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION notifications.authorize_android(job bigint, lease uuid, sent_token text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT EXISTS(
      SELECT 1 FROM notifications.order_push_queue q
      JOIN notifications.android_devices d ON d.installation_id=q.installation_id
      WHERE q.id=job AND q.lease_id=lease AND q.lease_until>statement_timestamp()
        AND d.token=sent_token
        AND ((q.message_id IS NOT NULL AND EXISTS(SELECT 1 FROM commerce.order_messages m
              WHERE m.id=q.message_id AND notifications.can_receive(d,m)))
          OR (q.offer_order_id IS NOT NULL AND notifications.can_receive_offer(d,q.offer_order_id,q.offer_expires_at)))
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.authorize_android(job bigint, lease uuid, sent_token text) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.authorize_android(job bigint, lease uuid, sent_token text) TO scope_runtime;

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
CREATE FUNCTION notifications.claim_android(lease uuid) RETURNS TABLE(job_id bigint, token text, attempts integer)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    DELETE FROM notifications.android_devices WHERE updated_at<=clock_timestamp()-interval '30 days';
    DELETE FROM notifications.order_push_queue q
      WHERE (q.attempts>=5 AND (q.lease_until IS NULL OR q.lease_until<clock_timestamp()))
       OR NOT EXISTS(SELECT 1 FROM notifications.android_devices d
        WHERE d.installation_id=q.installation_id AND
          ((q.message_id IS NOT NULL AND EXISTS(SELECT 1 FROM commerce.order_messages m
              WHERE m.id=q.message_id AND notifications.can_receive(d,m)))
           OR (q.offer_order_id IS NOT NULL AND notifications.can_receive_offer(d,q.offer_order_id,q.offer_expires_at))));
    RETURN QUERY
    WITH candidates AS (
      SELECT q.id FROM notifications.order_push_queue q
       WHERE q.available_at<=clock_timestamp() AND q.attempts<5
         AND (q.lease_until IS NULL OR q.lease_until<clock_timestamp())
       ORDER BY q.id FOR UPDATE SKIP LOCKED LIMIT 20
    ), claimed AS (
      UPDATE notifications.order_push_queue q SET lease_id=lease,lease_until=clock_timestamp()+interval '2 minutes',
        attempts=q.attempts+1 FROM candidates c WHERE q.id=c.id RETURNING q.*
    )
    SELECT c.id,d.token,c.attempts FROM claimed c JOIN notifications.android_devices d ON d.installation_id=c.installation_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.claim_android(lease uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.claim_android(lease uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.customer_address_bell(subject uuid, target bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce((
  SELECT jsonb_build_object('mode',coalesce(b.mode,'sound'),'quietStartMinute',b.quiet_start,
   'quietEndMinute',b.quiet_end,'revision',coalesce(b.revision,0)::text)
  FROM geography.customer_addresses a
  JOIN identity.identity_links l ON l.person_id=a.person_id AND l.provider_subject=subject
  LEFT JOIN notifications.address_arrival_bells b ON b.address_id=a.id
  WHERE a.id=target
 ),'404'::jsonb);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.customer_address_bell(subject uuid, target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.customer_address_bell(subject uuid, target bigint) TO scope_runtime;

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
CREATE FUNCTION notifications.finish_android(job bigint, lease uuid, sent_token text, outcome text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE installation uuid; attempt integer;
BEGIN
    SELECT q.installation_id,q.attempts INTO installation,attempt FROM notifications.order_push_queue q
      WHERE q.id=job AND q.lease_id=lease FOR UPDATE;
    IF NOT FOUND THEN RETURN; END IF;
    IF outcome='invalid' THEN
      DELETE FROM notifications.android_devices WHERE installation_id=installation AND token=sent_token;
    END IF;
    IF outcome IN ('sent','invalid') OR attempt>=5 THEN
      DELETE FROM notifications.order_push_queue WHERE id=job;
    ELSE
      UPDATE notifications.order_push_queue SET lease_id=NULL,lease_until=NULL,
        available_at=clock_timestamp()+make_interval(secs=>least(300,15*attempt)) WHERE id=job;
    END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.finish_android(job bigint, lease uuid, sent_token text, outcome text) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.finish_android(job bigint, lease uuid, sent_token text, outcome text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.register_android(subject uuid, installation uuid, role_value text, token_value text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE person bigint;
BEGIN
    IF installation IS NULL OR installation='00000000-0000-0000-0000-000000000000'::uuid
       OR token_value IS NULL OR char_length(token_value) NOT BETWEEN 20 AND 4096
       OR token_value !~ '^[A-Za-z0-9_:-]+$' THEN RETURN 400; END IF;
    SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
    IF person IS NULL OR NOT notifications.valid_role(person,role_value) THEN RETURN 404; END IF;
    PERFORM pg_advisory_xact_lock(81096,0);
    -- An installation ID alone cannot replace another person's device.
    IF EXISTS(SELECT 1 FROM notifications.android_devices d WHERE d.installation_id=installation
      AND d.person_id<>person AND d.token<>token_value) THEN RETURN 409; END IF;
    IF EXISTS(SELECT 1 FROM notifications.android_devices d WHERE d.installation_id=installation
      AND d.person_id=person AND d.role_name=role_value) THEN
      DELETE FROM notifications.android_devices WHERE token=token_value AND installation_id<>installation;
      UPDATE notifications.android_devices SET token=token_value,updated_at=clock_timestamp() WHERE installation_id=installation;
      RETURN 200;
    END IF;
    -- An account switch with the same token must never inherit queued events.
    DELETE FROM notifications.android_devices WHERE installation_id=installation OR token=token_value;
    INSERT INTO notifications.android_devices(installation_id,person_id,role_name,token)
      VALUES(installation,person,role_value,token_value);
    RETURN 200;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.register_android(subject uuid, installation uuid, role_value text, token_value text) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.register_android(subject uuid, installation uuid, role_value text, token_value text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.remove_android(subject uuid, installation uuid) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint;
BEGIN
    PERFORM pg_advisory_xact_lock(81096,0);
    SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
    IF person IS NULL THEN RETURN 404; END IF;
    DELETE FROM notifications.android_devices WHERE installation_id=installation AND person_id=person;
    RETURN 200;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.remove_android(subject uuid, installation uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.remove_android(subject uuid, installation uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.set_customer_address_bell(subject uuid, target bigint, expected bigint, requested_mode text, quiet_start integer, quiet_end integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE current_revision bigint;
BEGIN
 IF expected IS NULL OR expected<0 OR expected=9223372036854775807 OR requested_mode IS NULL OR requested_mode NOT IN ('sound','vibrate','silent')
  OR (quiet_start IS NULL)<>(quiet_end IS NULL)
  OR (quiet_start IS NOT NULL AND (quiet_start NOT BETWEEN 0 AND 1439 OR quiet_end NOT BETWEEN 0 AND 1439 OR quiet_start=quiet_end))
 THEN RETURN '400'::jsonb; END IF;
 PERFORM 1 FROM geography.customer_addresses a JOIN identity.identity_links l ON l.person_id=a.person_id
 WHERE a.id=target AND l.provider_subject=subject FOR UPDATE OF a FOR SHARE OF l;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT b.revision INTO current_revision FROM notifications.address_arrival_bells b WHERE b.address_id=target;
 IF coalesce(current_revision,0)<>expected THEN RETURN '409'::jsonb; END IF;
 INSERT INTO notifications.address_arrival_bells(address_id,mode,quiet_start,quiet_end,revision)
 VALUES(target,requested_mode,quiet_start,quiet_end,expected+1)
 ON CONFLICT(address_id) DO UPDATE SET mode=excluded.mode,quiet_start=excluded.quiet_start,
  quiet_end=excluded.quiet_end,revision=excluded.revision;
 RETURN notifications.customer_address_bell(subject,target);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.set_customer_address_bell(subject uuid, target bigint, expected bigint, requested_mode text, quiet_start integer, quiet_end integer) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.set_customer_address_bell(subject uuid, target bigint, expected bigint, requested_mode text, quiet_start integer, quiet_end integer) TO scope_runtime;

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
