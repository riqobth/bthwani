-- +goose Up
-- Permit execution of explicitly granted functions. Tables remain private.
GRANT USAGE ON SCHEMA shopping TO scope_runtime;

-- Quote revisions are assigned in increasing order under the request lock.
-- Accepting a quote uses that same lock as issuing and cancelling.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION shopping.issue_quote(
    subject uuid, target_request_id bigint, expected_revision bigint,
    quote_revision bigint, curr text, product_minor bigint,
    international_ship_minor bigint, duties_fees_minor bigint,
    local_delivery_minor bigint, expires_at timestamptz
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    actor_id bigint;
    req shopping.requests;
    next_quote bigint;
BEGIN
    IF NOT shopping.has_grant(subject, 'sourcing_manage') THEN
        RAISE EXCEPTION 'Shopping sourcing access denied' USING ERRCODE='42501';
    END IF;
    SELECT * INTO req FROM shopping.requests WHERE id=target_request_id FOR UPDATE;
    IF NOT FOUND OR req.revision <> expected_revision OR req.state NOT IN ('draft','quoted') THEN
        RAISE EXCEPTION 'Shopping request cannot be quoted' USING ERRCODE='PT409';
    END IF;
    SELECT coalesce(max(q.revision),0)+1 INTO next_quote
    FROM shopping.quotes q WHERE q.request_id=target_request_id;
    IF quote_revision <> next_quote OR expires_at <= clock_timestamp() THEN
        RAISE EXCEPTION 'Invalid quote revision or expiry' USING ERRCODE='PT409';
    END IF;
    SELECT person_id INTO actor_id FROM identity.identity_links WHERE provider_subject=subject;
    INSERT INTO shopping.quotes
        (request_id, revision, currency, product_minor, international_ship_minor,
         duties_fees_minor, local_delivery_minor, expires_at, created_by)
    VALUES (target_request_id, next_quote, curr, product_minor, international_ship_minor,
            duties_fees_minor, local_delivery_minor, expires_at, actor_id);
    UPDATE shopping.requests SET state='quoted', revision=revision+1, updated_at=clock_timestamp()
    WHERE id=target_request_id RETURNING revision INTO req.revision;
    RETURN req.revision;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION shopping.accept_quote(
    subject uuid, target_request_id bigint, expected_revision bigint, target_quote_revision bigint
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
    IF NOT FOUND OR req.revision <> expected_revision OR req.state <> 'quoted' THEN
        RAISE EXCEPTION 'Quote missing or revision conflict' USING ERRCODE='PT409';
    END IF;
    SELECT * INTO quote FROM shopping.quotes WHERE request_id=target_request_id
    ORDER BY revision DESC LIMIT 1;
    IF NOT FOUND OR quote.revision <> target_quote_revision OR quote.expires_at <= clock_timestamp() THEN
        RAISE EXCEPTION 'Quote missing, replaced or expired' USING ERRCODE='PT409';
    END IF;
    UPDATE shopping.quotes SET accepted_at=clock_timestamp() WHERE id=quote.id;
    UPDATE shopping.requests SET state='accepted', accepted_quote_revision=quote.revision,
        revision=revision+1, updated_at=clock_timestamp()
    WHERE id=target_request_id RETURNING revision INTO req.revision;
    RETURN req.revision;
END;
$$;
-- +goose StatementEnd
