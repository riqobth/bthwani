-- +goose Up
CREATE SCHEMA notifications;
REVOKE ALL ON SCHEMA notifications FROM PUBLIC;
GRANT USAGE ON SCHEMA notifications TO scope_runtime;

CREATE TABLE notifications.android_devices (
    installation_id uuid PRIMARY KEY,
    person_id bigint NOT NULL REFERENCES identity.people(id),
    role_name text NOT NULL CHECK (role_name IN ('customer','merchant','captain')),
    token text NOT NULL UNIQUE CHECK (char_length(token) BETWEEN 20 AND 4096 AND token ~ '^[A-Za-z0-9_:-]+$'),
    updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE notifications.order_push_queue (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    installation_id uuid NOT NULL REFERENCES notifications.android_devices(installation_id) ON DELETE CASCADE,
    message_id bigint REFERENCES commerce.order_messages(id),
    offer_order_id bigint REFERENCES commerce.orders(id),
    offer_expires_at timestamptz,
    CHECK ((message_id IS NOT NULL AND offer_order_id IS NULL AND offer_expires_at IS NULL)
       OR (message_id IS NULL AND offer_order_id IS NOT NULL AND offer_expires_at IS NOT NULL)),
    attempts integer NOT NULL DEFAULT 0,
    available_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    lease_id uuid,
    lease_until timestamptz,
    UNIQUE (installation_id,message_id),
    UNIQUE (installation_id,offer_order_id,offer_expires_at)
);
REVOKE ALL ON ALL TABLES IN SCHEMA notifications FROM PUBLIC,scope_runtime;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA notifications FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.valid_role(person bigint, role_name text) RETURNS boolean
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
    SELECT CASE role_name
      WHEN 'customer' THEN EXISTS(SELECT 1 FROM identity.people p WHERE p.id=person)
      WHEN 'merchant' THEN EXISTS(SELECT 1 FROM merchants.merchants m WHERE m.person_id=person AND m.state='active')
      WHEN 'captain' THEN EXISTS(SELECT 1 FROM fulfillment.captains c WHERE c.person_id=person AND c.active)
      ELSE false END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION notifications.register_android(subject uuid, installation uuid, role_value text, token_value text)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION notifications.remove_android(subject uuid, installation uuid)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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

-- +goose StatementBegin
CREATE FUNCTION notifications.can_receive(device notifications.android_devices, message commerce.order_messages)
RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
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

-- +goose StatementBegin
CREATE FUNCTION notifications.enqueue_order_message() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
    INSERT INTO notifications.order_push_queue(installation_id,message_id)
      SELECT d.installation_id,NEW.id FROM notifications.android_devices d
      WHERE notifications.can_receive(d,NEW);
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
CREATE TRIGGER enqueue_order_message AFTER INSERT ON commerce.order_messages
FOR EACH ROW EXECUTE FUNCTION notifications.enqueue_order_message();

-- +goose StatementBegin
CREATE FUNCTION notifications.can_receive_offer(device notifications.android_devices, target bigint, expires timestamptz)
RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
    SELECT device.role_name='captain' AND device.updated_at>statement_timestamp()-interval '30 days'
      AND expires>statement_timestamp() AND EXISTS(
        SELECT 1 FROM fulfillment.captain_tasks t
        JOIN identity.identity_links l ON l.provider_subject=t.provider_subject
        JOIN fulfillment.deliveries d ON d.order_id=t.order_id
        WHERE l.person_id=device.person_id AND t.order_id=target AND t.stage='offered'
          AND d.offer_expires_at=expires);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION notifications.enqueue_captain_offer() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
CREATE TRIGGER enqueue_captain_offer AFTER INSERT OR UPDATE OF stage,offer_expires_at ON fulfillment.deliveries
FOR EACH ROW EXECUTE FUNCTION notifications.enqueue_captain_offer();

-- +goose StatementBegin
CREATE FUNCTION notifications.claim_android(lease uuid)
RETURNS TABLE(job_id bigint, token text, attempts integer)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
    DELETE FROM notifications.android_devices WHERE updated_at<=clock_timestamp()-interval '30 days';
    DELETE FROM notifications.order_push_queue q
      WHERE NOT EXISTS(SELECT 1 FROM notifications.android_devices d
        WHERE d.installation_id=q.installation_id AND
          ((q.message_id IS NOT NULL AND EXISTS(SELECT 1 FROM commerce.order_messages m
              WHERE m.id=q.message_id AND notifications.can_receive(d,m)))
           OR (q.offer_order_id IS NOT NULL AND notifications.can_receive_offer(d,q.offer_order_id,q.offer_expires_at))));
    RETURN QUERY
    WITH candidates AS (
      SELECT q.id FROM notifications.order_push_queue q
       WHERE q.available_at<=clock_timestamp() AND (q.lease_until IS NULL OR q.lease_until<clock_timestamp())
       ORDER BY q.id FOR UPDATE SKIP LOCKED LIMIT 20
    ), claimed AS (
      UPDATE notifications.order_push_queue q SET lease_id=lease,lease_until=clock_timestamp()+interval '2 minutes',
        attempts=q.attempts+1 FROM candidates c WHERE q.id=c.id RETURNING q.*
    )
    SELECT c.id,d.token,c.attempts FROM claimed c JOIN notifications.android_devices d ON d.installation_id=c.installation_id;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION notifications.finish_android(job bigint, lease uuid, sent_token text, outcome text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA notifications FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION notifications.register_android(uuid,uuid,text,text),
 notifications.remove_android(uuid,uuid),notifications.claim_android(uuid),
 notifications.finish_android(bigint,uuid,text,text) TO scope_runtime;

-- +goose Down
-- Forward recovery preserves delivery state and device registrations.
