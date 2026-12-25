-- +goose Up
-- Authorized write operations for developer administration (#89) and assisted
-- global shopping (#91). All writes enforce dedicated grants or ownership,
-- revision fencing and least-privilege search_path=pg_catalog.

-- +goose StatementBegin
CREATE FUNCTION developer.create_credential(
    subject uuid,
    target_owner_scope text,
    target_key_prefix text,
    target_secret_hash text,
    target_scopes text[],
    target_expires_at timestamptz DEFAULT NULL
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    actor_id bigint;
    new_id bigint;
BEGIN
    IF NOT developer.has_grant(subject, 'credentials_manage') THEN
        RAISE EXCEPTION 'Developer credential write denied' USING ERRCODE='42501';
    END IF;
    SELECT l.person_id INTO actor_id
    FROM identity.identity_links l
    WHERE l.provider_subject = subject;

    INSERT INTO developer.api_credentials
        (owner_scope, key_prefix, secret_hash, scopes, expires_at, created_by)
    VALUES
        (target_owner_scope, target_key_prefix, target_secret_hash, target_scopes, target_expires_at, actor_id)
    RETURNING id INTO new_id;
    RETURN new_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.create_credential(uuid, text, text, text, text[], timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION developer.create_credential(uuid, text, text, text, text[], timestamptz) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION developer.revoke_credential(
    subject uuid,
    credential_id bigint,
    expected_revision bigint
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    next_rev bigint;
BEGIN
    IF NOT developer.has_grant(subject, 'credentials_manage') THEN
        RAISE EXCEPTION 'Developer credential revoke denied' USING ERRCODE='42501';
    END IF;
    UPDATE developer.api_credentials
    SET state = 'revoked',
        revoked_at = clock_timestamp(),
        revision = revision + 1
    WHERE id = credential_id
      AND revision = expected_revision
      AND state <> 'revoked'
    RETURNING revision INTO next_rev;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Credential conflict or already revoked' USING ERRCODE='PT409';
    END IF;
    RETURN next_rev;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.revoke_credential(uuid, bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION developer.revoke_credential(uuid, bigint, bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION developer.create_webhook_endpoint(
    subject uuid,
    target_owner_scope text,
    target_url text,
    target_events text[],
    target_signing_secret_hash text
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    actor_id bigint;
    new_id bigint;
BEGIN
    IF NOT developer.has_grant(subject, 'webhooks_manage') THEN
        RAISE EXCEPTION 'Developer webhook write denied' USING ERRCODE='42501';
    END IF;
    SELECT l.person_id INTO actor_id
    FROM identity.identity_links l
    WHERE l.provider_subject = subject;

    INSERT INTO developer.webhook_endpoints
        (owner_scope, destination_url, events, signing_secret_hash, created_by)
    VALUES
        (target_owner_scope, target_url, target_events, target_signing_secret_hash, actor_id)
    RETURNING id INTO new_id;
    RETURN new_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.create_webhook_endpoint(uuid, text, text, text[], text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION developer.create_webhook_endpoint(uuid, text, text, text[], text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.create_request(
    subject uuid,
    target_product_url text,
    target_options text,
    target_quantity bigint
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    customer_id bigint;
    new_id bigint;
BEGIN
    SELECT l.person_id INTO customer_id
    FROM identity.identity_links l
    WHERE l.provider_subject = subject;
    IF customer_id IS NULL THEN
        RAISE EXCEPTION 'Customer identity required' USING ERRCODE='42501';
    END IF;
    INSERT INTO shopping.requests (customer_person_id, product_url, options_text, quantity)
    VALUES (customer_id, target_product_url, coalesce(target_options, ''), target_quantity)
    RETURNING id INTO new_id;
    RETURN new_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.create_request(uuid, text, text, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION shopping.create_request(uuid, text, text, bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.cancel_request(
    subject uuid,
    request_id bigint,
    expected_revision bigint
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    customer_id bigint;
    next_rev bigint;
BEGIN
    SELECT l.person_id INTO customer_id
    FROM identity.identity_links l
    WHERE l.provider_subject = subject;
    IF customer_id IS NULL THEN
        RAISE EXCEPTION 'Customer identity required' USING ERRCODE='42501';
    END IF;
    UPDATE shopping.requests
    SET state = 'cancelled',
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE id = request_id
      AND customer_person_id = customer_id
      AND revision = expected_revision
      AND state IN ('draft', 'quoted', 'accepted')
    RETURNING revision INTO next_rev;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Shopping request cannot be cancelled' USING ERRCODE='PT409';
    END IF;
    RETURN next_rev;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.cancel_request(uuid, bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION shopping.cancel_request(uuid, bigint, bigint) TO scope_runtime;
