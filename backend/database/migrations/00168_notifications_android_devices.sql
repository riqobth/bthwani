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
