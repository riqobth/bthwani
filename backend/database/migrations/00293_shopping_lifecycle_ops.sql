-- +goose Up
-- Complete assisted global shopping lifecycle SQL operations (#91, specs/328).
-- Strict grant separation: sourcing_manage, hub_receive, group_assign.
-- Owning Customer explicitly accepts an unexpired quote before purchase.

-- +goose StatementBegin
CREATE FUNCTION shopping.issue_quote(
    subject uuid,
    target_request_id bigint,
    expected_revision bigint,
    quote_revision bigint,
    curr text,
    product_minor bigint,
    international_ship_minor bigint,
    duties_fees_minor bigint,
    local_delivery_minor bigint,
    expires_at timestamptz
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    actor_id bigint;
    next_rev bigint;
BEGIN
    IF NOT shopping.has_grant(subject, 'sourcing_manage') THEN
        RAISE EXCEPTION 'Shopping sourcing access denied' USING ERRCODE='42501';
    END IF;
    IF expires_at <= statement_timestamp() THEN
        RAISE EXCEPTION 'Quote expiry must be in the future' USING ERRCODE='22023';
    END IF;
    SELECT l.person_id INTO actor_id
    FROM identity.identity_links l
    WHERE l.provider_subject = subject;

    UPDATE shopping.requests
    SET state = 'quoted',
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE id = target_request_id
      AND revision = expected_revision
      AND state IN ('draft', 'quoted')
    RETURNING revision INTO next_rev;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Shopping request cannot be quoted' USING ERRCODE='PT409';
    END IF;

    INSERT INTO shopping.quotes
        (request_id, revision, currency, product_minor, international_ship_minor, duties_fees_minor, local_delivery_minor, expires_at, created_by)
    VALUES
        (target_request_id, quote_revision, curr, product_minor, international_ship_minor, duties_fees_minor, local_delivery_minor, expires_at, actor_id);
    RETURN next_rev;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.issue_quote(uuid, bigint, bigint, bigint, text, bigint, bigint, bigint, bigint, timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION shopping.issue_quote(uuid, bigint, bigint, bigint, text, bigint, bigint, bigint, bigint, timestamptz) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.accept_quote(
    subject uuid,
    target_request_id bigint,
    expected_revision bigint,
    target_quote_revision bigint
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

    UPDATE shopping.quotes q
    SET accepted_at = clock_timestamp()
    FROM shopping.requests r
    WHERE r.id = target_request_id
      AND r.customer_person_id = customer_id
      AND r.revision = expected_revision
      AND r.state = 'quoted'
      AND q.request_id = r.id
      AND q.revision = target_quote_revision
      AND q.expires_at > statement_timestamp();
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Quote missing, expired or revision conflict' USING ERRCODE='PT409';
    END IF;

    UPDATE shopping.requests
    SET state = 'accepted',
        accepted_quote_revision = target_quote_revision,
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE id = target_request_id
    RETURNING revision INTO next_rev;
    RETURN next_rev;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.accept_quote(uuid, bigint, bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION shopping.accept_quote(uuid, bigint, bigint, bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.record_purchase_outcome(
    subject uuid,
    target_request_id bigint,
    expected_revision bigint,
    target_command_id uuid,
    outcome text,
    ext_ref text DEFAULT NULL,
    diag text DEFAULT NULL
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    actor_id bigint;
    next_state text;
    next_rev bigint;
BEGIN
    IF NOT shopping.has_grant(subject, 'sourcing_manage') THEN
        RAISE EXCEPTION 'Shopping sourcing access denied' USING ERRCODE='42501';
    END IF;
    SELECT l.person_id INTO actor_id
    FROM identity.identity_links l
    WHERE l.provider_subject = subject;

    IF outcome = 'confirmed' THEN
        IF ext_ref IS NULL OR char_length(btrim(ext_ref)) = 0 THEN
            RAISE EXCEPTION 'Confirmed purchase requires reference' USING ERRCODE='22023';
        END IF;
        next_state := 'purchased';
    ELSIF outcome = 'unknown' THEN
        next_state := 'purchase_unknown';
    ELSIF outcome = 'failed' THEN
        next_state := 'accepted';
    ELSE
        RAISE EXCEPTION 'Invalid purchase outcome' USING ERRCODE='22023';
    END IF;

    UPDATE shopping.requests
    SET state = next_state,
        purchase_ref = CASE WHEN outcome = 'confirmed' THEN btrim(ext_ref) ELSE purchase_ref END,
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE id = target_request_id
      AND revision = expected_revision
      AND state IN ('accepted', 'purchasing', 'purchase_unknown')
    RETURNING revision INTO next_rev;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Shopping request cannot record purchase outcome' USING ERRCODE='PT409';
    END IF;

    INSERT INTO shopping.purchase_attempts (request_id, command_id, status, external_ref, diagnostic_code, created_by)
    VALUES (target_request_id, target_command_id, outcome, NULLIF(btrim(coalesce(ext_ref, '')), ''), diag, actor_id);
    RETURN next_rev;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.record_purchase_outcome(uuid, bigint, bigint, uuid, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION shopping.record_purchase_outcome(uuid, bigint, bigint, uuid, text, text, text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.record_hub_receipt(
    subject uuid,
    target_request_id bigint,
    expected_revision bigint,
    note text DEFAULT ''
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    actor_id bigint;
    next_rev bigint;
BEGIN
    IF NOT shopping.has_grant(subject, 'hub_receive') THEN
        RAISE EXCEPTION 'Shopping hub receipt access denied' USING ERRCODE='42501';
    END IF;
    SELECT l.person_id INTO actor_id
    FROM identity.identity_links l
    WHERE l.provider_subject = subject;

    UPDATE shopping.requests
    SET state = 'received_hub',
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE id = target_request_id
      AND revision = expected_revision
      AND state = 'purchased'
    RETURNING revision INTO next_rev;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Shopping request must be purchased before hub receipt' USING ERRCODE='PT409';
    END IF;

    INSERT INTO shopping.hub_receipts (request_id, condition_note, received_by)
    VALUES (target_request_id, coalesce(note, ''), actor_id);
    RETURN next_rev;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.record_hub_receipt(uuid, bigint, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION shopping.record_hub_receipt(uuid, bigint, bigint, text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.assign_local_group(
    subject uuid,
    target_request_id bigint,
    expected_revision bigint,
    group_id text,
    captain_id bigint
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    next_rev bigint;
BEGIN
    IF NOT shopping.has_grant(subject, 'group_assign') THEN
        RAISE EXCEPTION 'Shopping group assignment access denied' USING ERRCODE='42501';
    END IF;
    IF group_id IS NULL OR char_length(btrim(group_id)) = 0 OR captain_id IS NULL OR captain_id < 1 THEN
        RAISE EXCEPTION 'Valid group and captain required' USING ERRCODE='22023';
    END IF;

    UPDATE shopping.requests r
    SET state = 'grouped_assigned',
        local_group_id = btrim(group_id),
        assigned_captain_person_id = captain_id,
        revision = r.revision + 1,
        updated_at = clock_timestamp()
    WHERE r.id = target_request_id
      AND r.revision = expected_revision
      AND r.state = 'received_hub'
      AND EXISTS (SELECT FROM shopping.hub_receipts hr WHERE hr.request_id = r.id)
    RETURNING r.revision INTO next_rev;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Hub receipt required before grouped local assignment' USING ERRCODE='PT409';
    END IF;
    RETURN next_rev;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.assign_local_group(uuid, bigint, bigint, text, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION shopping.assign_local_group(uuid, bigint, bigint, text, bigint) TO scope_runtime;
