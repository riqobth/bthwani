-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION shopping.accept_quote(subject uuid, target_request_id bigint, expected_revision bigint, target_quote_revision bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    customer_id bigint;
    req shopping.requests;
    quote shopping.quotes;
BEGIN
    SELECT person_id INTO customer_id FROM identity.identity_links WHERE provider_subject=subject;
    IF customer_id IS NULL THEN
        RAISE EXCEPTION 'Customer identity required' USING ERRCODE='42501';
    END IF;
    SELECT * INTO req FROM shopping.requests
    WHERE id=target_request_id AND customer_person_id=customer_id FOR UPDATE;
    IF NOT FOUND OR req.revision IS DISTINCT FROM expected_revision OR req.state <> 'quoted' THEN
        RAISE EXCEPTION 'Quote missing or revision conflict' USING ERRCODE='PT409';
    END IF;
    SELECT * INTO quote FROM shopping.quotes WHERE request_id=target_request_id
    ORDER BY revision DESC LIMIT 1;
    IF NOT FOUND OR quote.revision IS DISTINCT FROM target_quote_revision OR quote.expires_at <= clock_timestamp()
       OR quote.destination_request_id IS DISTINCT FROM req.id OR quote.estimated_delivery_at IS NULL OR quote.estimated_delivery_at <= clock_timestamp() THEN
        RAISE EXCEPTION 'Quote missing, replaced or expired' USING ERRCODE='PT409';
    END IF;
    PERFORM shopping.require_active_destination(req.id);
    UPDATE shopping.quotes SET accepted_at=clock_timestamp() WHERE id=quote.id;
    UPDATE shopping.requests SET state='accepted',accepted_quote_revision=quote.revision,
      revision=revision+1,updated_at=clock_timestamp() WHERE id=target_request_id RETURNING revision INTO req.revision;
    RETURN req.revision;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.accept_quote(subject uuid, target_request_id bigint, expected_revision bigint, target_quote_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.accept_quote(subject uuid, target_request_id bigint, expected_revision bigint, target_quote_revision bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.issue_quote(subject uuid, target_request_id bigint, expected_revision bigint, quote_revision bigint, curr text, product_minor bigint, international_ship_minor bigint, duties_fees_minor bigint, local_delivery_minor bigint, expires_at timestamp with time zone) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor_id bigint; next_rev bigint;
BEGIN
    IF NOT shopping.has_grant(subject,'sourcing_manage') THEN
        RAISE EXCEPTION 'Shopping sourcing access denied' USING ERRCODE='42501';
    END IF;
    IF expires_at IS NULL OR expires_at<=clock_timestamp() THEN
        RAISE EXCEPTION 'Quote expiry must be in the future' USING ERRCODE='22023';
    END IF;
    SELECT person_id INTO actor_id FROM identity.identity_links WHERE provider_subject=subject;
    UPDATE shopping.requests r SET state='quoted',accepted_quote_revision=NULL,
      revision=r.revision+1,updated_at=clock_timestamp()
    WHERE r.id=target_request_id AND r.revision=expected_revision AND r.state IN ('draft','quoted','accepted')
      AND NOT EXISTS (SELECT FROM shopping.purchase_attempts a WHERE a.request_id=r.id AND a.status IN ('pending','unknown'))
    RETURNING r.revision INTO next_rev;
    IF NOT FOUND THEN RAISE EXCEPTION 'Shopping request cannot be quoted' USING ERRCODE='PT409'; END IF;
    INSERT INTO shopping.quotes(request_id,revision,currency,product_minor,international_ship_minor,duties_fees_minor,
      local_delivery_minor,expires_at,created_by)
    VALUES(target_request_id,quote_revision,curr,product_minor,international_ship_minor,duties_fees_minor,
      local_delivery_minor,expires_at,actor_id);
    RETURN next_rev;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.issue_quote(subject uuid, target_request_id bigint, expected_revision bigint, quote_revision bigint, curr text, product_minor bigint, international_ship_minor bigint, duties_fees_minor bigint, local_delivery_minor bigint, expires_at timestamp with time zone) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION shopping.issue_quote_with_estimate(subject uuid, target_request_id bigint, expected_revision bigint, quote_revision bigint, curr text, product_minor bigint, international_ship_minor bigint, duties_fees_minor bigint, local_delivery_minor bigint, expires_at timestamp with time zone, estimated_delivery_at timestamp with time zone) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    next_revision bigint;
    current_quote_revision bigint;
BEGIN
    IF NOT shopping.has_grant(subject,'sourcing_manage') THEN
        RAISE EXCEPTION 'Shopping sourcing access denied' USING ERRCODE='42501';
    END IF;
    -- Serialize the quote sequence with acceptance and other quote writers.
    PERFORM 1 FROM shopping.requests WHERE id=target_request_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Shopping request missing' USING ERRCODE='PT409';
    END IF;
    PERFORM shopping.require_active_destination(target_request_id);
    SELECT coalesce(max(q.revision),0) INTO current_quote_revision
    FROM shopping.quotes q WHERE q.request_id=target_request_id;
    IF quote_revision IS NULL OR quote_revision <> current_quote_revision+1 THEN
        RAISE EXCEPTION 'Quote revision must follow the current quote' USING ERRCODE='PT409';
    END IF;
    IF estimated_delivery_at IS NULL OR estimated_delivery_at <= clock_timestamp() THEN
        RAISE EXCEPTION 'Future delivery estimate required' USING ERRCODE='22023';
    END IF;
    next_revision := shopping.issue_quote(subject,target_request_id,expected_revision,quote_revision,
      curr,product_minor,international_ship_minor,duties_fees_minor,local_delivery_minor,expires_at);
    UPDATE shopping.quotes q SET estimated_delivery_at=issue_quote_with_estimate.estimated_delivery_at,destination_request_id=target_request_id
    WHERE q.request_id=target_request_id AND q.revision=quote_revision;
    RETURN next_revision;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.issue_quote_with_estimate(subject uuid, target_request_id bigint, expected_revision bigint, quote_revision bigint, curr text, product_minor bigint, international_ship_minor bigint, duties_fees_minor bigint, local_delivery_minor bigint, expires_at timestamp with time zone, estimated_delivery_at timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.issue_quote_with_estimate(subject uuid, target_request_id bigint, expected_revision bigint, quote_revision bigint, curr text, product_minor bigint, international_ship_minor bigint, duties_fees_minor bigint, local_delivery_minor bigint, expires_at timestamp with time zone, estimated_delivery_at timestamp with time zone) TO scope_runtime;
