-- +goose Up
ALTER TABLE shopping.quotes ADD CONSTRAINT shopping_quote_safe_total
    CHECK (product_minor::numeric + international_ship_minor + duties_fees_minor + local_delivery_minor <= 9007199254740991);
ALTER TABLE shopping.quotes ADD COLUMN estimated_delivery_at timestamptz;
-- One projection serves both scoped readers. The private view contains only
-- customer-safe fields and never exposes purchasing references or notes.
CREATE VIEW shopping.request_projection AS
SELECT r.id,r.product_url,r.options_text,r.quantity,r.state,
       r.accepted_quote_revision,r.revision,r.created_at,r.updated_at,
       (SELECT jsonb_build_object(
           'revision',q.revision,'currency',q.currency,'productMinor',q.product_minor,
           'internationalShipMinor',q.international_ship_minor,'dutiesFeesMinor',q.duties_fees_minor,
           'localDeliveryMinor',q.local_delivery_minor,'expiresAt',q.expires_at,
           'estimatedDeliveryAt',q.estimated_delivery_at)
        FROM shopping.quotes q WHERE q.request_id=r.id ORDER BY q.revision DESC LIMIT 1) AS quote
FROM shopping.requests r;
REVOKE ALL ON shopping.request_projection FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.list_customer_requests_with_quotes(subject uuid, before_id bigint DEFAULT NULL)
RETURNS SETOF shopping.request_projection
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT p.* FROM shopping.request_projection p
    JOIN shopping.requests r ON r.id=p.id
    JOIN identity.identity_links l ON l.person_id=r.customer_person_id
    WHERE l.provider_subject=subject AND (before_id IS NULL OR p.id<before_id)
    ORDER BY p.id DESC LIMIT 50;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.list_customer_requests_with_quotes(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION shopping.list_customer_requests_with_quotes(uuid,bigint) TO scope_runtime;
REVOKE EXECUTE ON FUNCTION shopping.list_customer_requests(uuid,bigint) FROM scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.customer_request_by_key(subject uuid, target_key uuid)
RETURNS SETOF shopping.request_projection
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT p.* FROM shopping.request_projection p
    JOIN shopping.requests r ON r.id=p.id
    JOIN identity.identity_links l ON l.person_id=r.customer_person_id
    WHERE l.provider_subject=subject AND r.creation_key=target_key;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.customer_request_by_key(uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION shopping.customer_request_by_key(uuid,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.list_operator_requests(subject uuid, before_id bigint DEFAULT NULL)
RETURNS SETOF shopping.request_projection
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    sourcing boolean := shopping.has_grant(subject,'sourcing_manage');
    receiving boolean := shopping.has_grant(subject,'hub_receive');
    assigning boolean := shopping.has_grant(subject,'group_assign');
BEGIN
    IF NOT (sourcing OR receiving OR assigning) THEN
        RAISE EXCEPTION 'Shopping access denied' USING ERRCODE='42501';
    END IF;
    RETURN QUERY SELECT p.* FROM shopping.request_projection p
    WHERE (before_id IS NULL OR p.id<before_id) AND (
      (sourcing AND p.state IN ('draft','quoted','accepted','purchasing','purchase_unknown','purchased'))
      OR (receiving AND p.state IN ('purchased','received_hub'))
      OR (assigning AND p.state IN ('received_hub','grouped_assigned','delivered'))
    ) ORDER BY p.id DESC LIMIT 50;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.list_operator_requests(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION shopping.list_operator_requests(uuid,bigint) TO scope_runtime;

-- The estimate is captured with the immutable quote. Historical quotes without
-- an estimate remain readable and require a new quote before acceptance.
-- +goose StatementBegin
CREATE FUNCTION shopping.issue_quote_with_estimate(
    subject uuid, target_request_id bigint, expected_revision bigint, quote_revision bigint,
    curr text, product_minor bigint, international_ship_minor bigint, duties_fees_minor bigint,
    local_delivery_minor bigint, expires_at timestamptz, estimated_delivery_at timestamptz
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
    UPDATE shopping.quotes q SET estimated_delivery_at=issue_quote_with_estimate.estimated_delivery_at
    WHERE q.request_id=target_request_id AND q.revision=quote_revision;
    RETURN next_revision;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.issue_quote_with_estimate(uuid,bigint,bigint,bigint,text,bigint,bigint,bigint,bigint,timestamptz,timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION shopping.issue_quote_with_estimate(uuid,bigint,bigint,bigint,text,bigint,bigint,bigint,bigint,timestamptz,timestamptz) TO scope_runtime;
REVOKE EXECUTE ON FUNCTION shopping.issue_quote(uuid,bigint,bigint,bigint,text,bigint,bigint,bigint,bigint,timestamptz) FROM scope_runtime;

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
    IF NOT FOUND OR quote.revision <> target_quote_revision OR quote.expires_at <= clock_timestamp()
       OR quote.estimated_delivery_at IS NULL OR quote.estimated_delivery_at <= clock_timestamp() THEN
        RAISE EXCEPTION 'Quote missing, replaced or expired' USING ERRCODE='PT409';
    END IF;
    UPDATE shopping.quotes SET accepted_at=clock_timestamp() WHERE id=quote.id;
    UPDATE shopping.requests SET state='accepted',accepted_quote_revision=quote.revision,
      revision=revision+1,updated_at=clock_timestamp() WHERE id=target_request_id RETURNING revision INTO req.revision;
    RETURN req.revision;
END;
$$;
-- +goose StatementEnd

-- These legacy operations can record a purchase without a durable intent or
-- assign an arbitrary Captain without fulfillment custody. Keep them unavailable
-- to the application until the owning workflows can enforce those boundaries.
REVOKE EXECUTE ON FUNCTION shopping.record_purchase_outcome(uuid,bigint,bigint,uuid,text,text,text) FROM scope_runtime;
REVOKE EXECUTE ON FUNCTION shopping.assign_local_group(uuid,bigint,bigint,text,bigint) FROM scope_runtime;
