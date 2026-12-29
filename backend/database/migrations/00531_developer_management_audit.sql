-- +goose Up
-- Management actions retain an immutable, secret-free audit record.
CREATE TABLE developer.management_events (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 actor_person_id bigint NOT NULL REFERENCES identity.people(id),
 owner_scope text NOT NULL,
 action text NOT NULL CHECK(action IN ('credential.created','credential.rotated','credential.revoked','webhook.created','webhook.disabled')),
 resource_id bigint NOT NULL CHECK(resource_id>0),
 revision bigint NOT NULL CHECK(revision>0),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
REVOKE ALL ON developer.management_events FROM PUBLIC;
-- +goose StatementBegin
CREATE FUNCTION developer.keep_management_events() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 RAISE EXCEPTION 'Developer management events are immutable' USING ERRCODE='55000';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.keep_management_events() FROM PUBLIC;
-- +goose StatementBegin
CREATE FUNCTION developer.record_management_event(subject uuid, target_scope text, event_action text, target_id bigint, target_revision bigint) RETURNS void
 LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 INSERT INTO developer.management_events(actor_person_id,owner_scope,action,resource_id,revision)
 SELECT person_id,target_scope,event_action,target_id,target_revision
 FROM identity.identity_links WHERE provider_subject=subject;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.record_management_event(subject uuid, target_scope text, event_action text, target_id bigint, target_revision bigint) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION developer.create_credential(subject uuid, target_owner_scope text, target_key_prefix text, target_secret_hash text, target_scopes text[], target_expires_at timestamp with time zone DEFAULT NULL::timestamp with time zone) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor_id bigint; new_id bigint;
BEGIN
    IF NOT developer.has_scope_grant(subject,'credentials_manage',target_owner_scope) THEN
        RAISE EXCEPTION 'Developer credential write denied' USING ERRCODE='42501';
    END IF;
    IF target_expires_at IS NOT NULL AND target_expires_at<=clock_timestamp() THEN
        RAISE EXCEPTION 'Credential expiry must be in the future' USING ERRCODE='22023';
    END IF;
    SELECT person_id INTO actor_id FROM identity.identity_links WHERE provider_subject=subject;
    INSERT INTO developer.api_credentials(owner_scope,key_prefix,secret_hash,scopes,expires_at,created_by)
    VALUES(target_owner_scope,target_key_prefix,target_secret_hash,target_scopes,target_expires_at,actor_id)
    RETURNING id INTO new_id;
    PERFORM developer.record_management_event(subject,target_owner_scope,'credential.created',new_id,1);
    RETURN new_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.create_credential(subject uuid, target_owner_scope text, target_key_prefix text, target_secret_hash text, target_scopes text[], target_expires_at timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.create_credential(subject uuid, target_owner_scope text, target_key_prefix text, target_secret_hash text, target_scopes text[], target_expires_at timestamp with time zone) TO scope_runtime;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION developer.revoke_credential(subject uuid, credential_id bigint, expected_revision bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE target_scope text; next_rev bigint;
BEGIN
    SELECT owner_scope INTO target_scope FROM developer.api_credentials WHERE id=credential_id FOR UPDATE;
    IF target_scope IS NULL OR NOT developer.has_scope_grant(subject,'credentials_manage',target_scope) THEN
        RAISE EXCEPTION 'Developer credential access denied' USING ERRCODE='42501';
    END IF;
    UPDATE developer.api_credentials SET state='revoked',revoked_at=clock_timestamp(),revision=revision+1
    WHERE id=credential_id AND revision=expected_revision AND state<>'revoked' RETURNING revision INTO next_rev;
    IF NOT FOUND THEN RAISE EXCEPTION 'Credential conflict' USING ERRCODE='PT409'; END IF;
    PERFORM developer.record_management_event(subject,target_scope,'credential.revoked',credential_id,next_rev);
    RETURN next_rev;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.revoke_credential(subject uuid, credential_id bigint, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.revoke_credential(subject uuid, credential_id bigint, expected_revision bigint) TO scope_runtime;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION developer.create_webhook_endpoint(subject uuid, target_owner_scope text, target_url text, target_events text[], target_signing_secret_hash text, target_signing_secret_ciphertext text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor_id bigint;
    new_id bigint;
BEGIN
    IF NOT developer.has_scope_grant(subject, 'webhooks_manage', target_owner_scope) THEN
        RAISE EXCEPTION 'Developer webhook write denied' USING ERRCODE='42501';
    END IF;
    IF target_signing_secret_ciphertext IS NULL OR char_length(target_signing_secret_ciphertext) = 0 THEN
        RAISE EXCEPTION 'Missing encrypted signing secret' USING ERRCODE='22023';
    END IF;
    SELECT l.person_id INTO actor_id
    FROM identity.identity_links l
    WHERE l.provider_subject = subject;

    INSERT INTO developer.webhook_endpoints
        (owner_scope, destination_url, events, signing_secret_hash, signing_secret_ciphertext, created_by)
    VALUES
        (target_owner_scope, target_url, target_events, target_signing_secret_hash, target_signing_secret_ciphertext, actor_id)
    RETURNING id INTO new_id;
    PERFORM developer.record_management_event(subject,target_owner_scope,'webhook.created',new_id,1);
    RETURN new_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.create_webhook_endpoint(subject uuid, target_owner_scope text, target_url text, target_events text[], target_signing_secret_hash text, target_signing_secret_ciphertext text) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.create_webhook_endpoint(subject uuid, target_owner_scope text, target_url text, target_events text[], target_signing_secret_hash text, target_signing_secret_ciphertext text) TO scope_runtime;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION developer.revoke_webhook_endpoint(subject uuid, endpoint_id bigint, expected_revision bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    target_scope text;
    next_rev bigint;
BEGIN
    SELECT e.owner_scope INTO target_scope
    FROM developer.webhook_endpoints e
    WHERE e.id = endpoint_id
    FOR UPDATE;
    IF target_scope IS NULL OR NOT developer.has_scope_grant(subject, 'webhooks_manage', target_scope) THEN
        RAISE EXCEPTION 'Developer webhook access denied' USING ERRCODE='42501';
    END IF;
    UPDATE developer.webhook_endpoints
    SET state = 'disabled', updated_at = clock_timestamp(), revision = revision + 1
    WHERE id = endpoint_id AND revision = expected_revision AND state <> 'disabled'
    RETURNING revision INTO next_rev;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Webhook endpoint conflict' USING ERRCODE='PT409';
    END IF;
    PERFORM developer.record_management_event(subject,target_scope,'webhook.disabled',endpoint_id,next_rev);
    RETURN next_rev;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.revoke_webhook_endpoint(subject uuid, endpoint_id bigint, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.revoke_webhook_endpoint(subject uuid, endpoint_id bigint, expected_revision bigint) TO scope_runtime;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION developer.rotate_credential(subject uuid, credential_id bigint, expected_revision bigint, new_prefix text, new_hash text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE old developer.api_credentials%ROWTYPE; new_id bigint;
BEGIN
 SELECT * INTO old FROM developer.api_credentials WHERE id=credential_id FOR UPDATE;
 IF NOT FOUND OR NOT developer.has_scope_grant(subject,'credentials_manage',old.owner_scope) THEN
  RAISE EXCEPTION 'Developer credential access denied' USING ERRCODE='42501';
 END IF;
 IF old.revision<>expected_revision OR old.state<>'active'
  OR (old.expires_at IS NOT NULL AND old.expires_at<=clock_timestamp()) THEN
  RAISE EXCEPTION 'Credential conflict' USING ERRCODE='PT409';
 END IF;
 new_id:=developer.create_credential(subject,old.owner_scope,new_prefix,new_hash,old.scopes,old.expires_at);
 UPDATE developer.api_credentials SET state='rotated',revision=revision+1 WHERE id=credential_id;
 PERFORM developer.record_management_event(subject,old.owner_scope,'credential.rotated',credential_id,old.revision+1);
 RETURN jsonb_build_object('id',new_id,'ownerScope',old.owner_scope,'keyPrefix',new_prefix,
  'scopes',old.scopes,'revision',1);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.rotate_credential(subject uuid, credential_id bigint, expected_revision bigint, new_prefix text, new_hash text) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.rotate_credential(subject uuid, credential_id bigint, expected_revision bigint, new_prefix text, new_hash text) TO scope_runtime;
