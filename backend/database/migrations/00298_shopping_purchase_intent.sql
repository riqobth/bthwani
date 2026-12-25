-- +goose Up
-- Preserve historical attempts. Only attempts created through begin_purchase
-- can be resolved through the runtime API.
ALTER TABLE shopping.purchase_attempts
    ADD COLUMN expected_revision bigint,
    ADD COLUMN quote_revision bigint,
    ADD CONSTRAINT shopping_purchase_intent_binding CHECK (
      (expected_revision IS NULL AND quote_revision IS NULL) OR
      (expected_revision IS NOT NULL AND quote_revision IS NOT NULL AND expected_revision > 0 AND quote_revision > 0)
    ),
    ADD CONSTRAINT shopping_purchase_quote FOREIGN KEY (request_id,quote_revision)
      REFERENCES shopping.quotes(request_id,revision);
CREATE TABLE shopping.purchase_events (
    attempt_id bigint NOT NULL REFERENCES shopping.purchase_attempts(id),
    status text NOT NULL CHECK (status IN ('confirmed','failed','unknown')),
    from_revision bigint NOT NULL CHECK (from_revision>0),
    to_revision bigint NOT NULL CHECK (to_revision=from_revision+1),
    external_ref text CHECK (external_ref IS NULL OR char_length(external_ref)<=128),
    diagnostic_code text CHECK (diagnostic_code IS NULL OR char_length(diagnostic_code)<=256),
    recorded_by bigint NOT NULL REFERENCES identity.people(id),
    recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (attempt_id,status),
    CHECK ((status='confirmed' AND external_ref IS NOT NULL AND btrim(external_ref)<>'')
       OR (status<>'confirmed' AND external_ref IS NULL AND diagnostic_code IS NOT NULL AND btrim(diagnostic_code)<>''))
);
REVOKE ALL ON shopping.purchase_events FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.begin_purchase(subject uuid, target_request_id bigint, expected_revision bigint, target_command_id uuid)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    actor_id bigint;
    req shopping.requests;
    attempt shopping.purchase_attempts;
    quote shopping.quotes;
BEGIN
    IF NOT shopping.has_grant(subject,'sourcing_manage') THEN
        RAISE EXCEPTION 'Shopping sourcing access denied' USING ERRCODE='42501';
    END IF;
    IF target_command_id IS NULL OR target_command_id='00000000-0000-0000-0000-000000000000'::uuid
       OR expected_revision IS NULL OR expected_revision<1 THEN
        RAISE EXCEPTION 'Purchase command and revision required' USING ERRCODE='22023';
    END IF;
    SELECT person_id INTO actor_id FROM identity.identity_links WHERE provider_subject=subject;
    SELECT * INTO req FROM shopping.requests WHERE id=target_request_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Shopping request missing' USING ERRCODE='PT409'; END IF;
    SELECT * INTO attempt FROM shopping.purchase_attempts WHERE command_id=target_command_id;
    IF FOUND THEN
        IF attempt.request_id=target_request_id AND attempt.expected_revision=begin_purchase.expected_revision
           AND attempt.created_by=actor_id THEN RETURN attempt.expected_revision+1; END IF;
        RAISE EXCEPTION 'Purchase command has different input' USING ERRCODE='PT409';
    END IF;
    IF req.revision<>expected_revision OR req.state<>'accepted' OR req.accepted_quote_revision IS NULL
       OR EXISTS (SELECT FROM shopping.purchase_attempts a WHERE a.request_id=req.id AND a.status IN ('pending','unknown')) THEN
        RAISE EXCEPTION 'Purchase requires an accepted quote without an unresolved attempt' USING ERRCODE='PT409';
    END IF;
    SELECT * INTO quote FROM shopping.quotes q WHERE q.request_id=req.id AND q.revision=req.accepted_quote_revision;
    IF NOT FOUND OR quote.accepted_at IS NULL OR quote.expires_at<=clock_timestamp()
       OR quote.estimated_delivery_at IS NULL OR quote.estimated_delivery_at<=clock_timestamp()
       OR EXISTS (SELECT FROM shopping.quotes newer WHERE newer.request_id=req.id AND newer.revision>quote.revision) THEN
        RAISE EXCEPTION 'Accepted quote expired or incomplete' USING ERRCODE='PT409';
    END IF;
    INSERT INTO shopping.purchase_attempts(request_id,command_id,status,created_by,expected_revision,quote_revision)
    VALUES(req.id,target_command_id,'pending',actor_id,req.revision,quote.revision)
    ON CONFLICT (command_id) DO NOTHING RETURNING * INTO attempt;
    IF NOT FOUND THEN
        SELECT * INTO STRICT attempt FROM shopping.purchase_attempts WHERE command_id=target_command_id;
        IF attempt.request_id=target_request_id AND attempt.expected_revision=begin_purchase.expected_revision
           AND attempt.created_by=actor_id THEN RETURN attempt.expected_revision+1; END IF;
        RAISE EXCEPTION 'Purchase command has different input' USING ERRCODE='PT409';
    END IF;
    UPDATE shopping.requests SET state='purchasing',revision=revision+1,updated_at=clock_timestamp()
    WHERE id=req.id;
    RETURN req.revision+1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.begin_purchase(uuid,bigint,bigint,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION shopping.begin_purchase(uuid,bigint,bigint,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION shopping.record_purchase_outcome(
    subject uuid, target_request_id bigint, expected_revision bigint, target_command_id uuid,
    outcome text, ext_ref text DEFAULT NULL, diag text DEFAULT NULL
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    actor_id bigint;
    req shopping.requests;
    attempt shopping.purchase_attempts;
    event shopping.purchase_events;
    next_state text;
    clean_ref text := nullif(btrim(ext_ref),'');
    clean_diag text := nullif(btrim(diag),'');
BEGIN
    IF NOT shopping.has_grant(subject,'sourcing_manage') THEN
        RAISE EXCEPTION 'Shopping sourcing access denied' USING ERRCODE='42501';
    END IF;
    IF outcome IS NULL OR outcome NOT IN ('confirmed','failed','unknown')
       OR (outcome='confirmed' AND (clean_ref IS NULL OR char_length(clean_ref)>128))
       OR (outcome<>'confirmed' AND (clean_ref IS NOT NULL OR clean_diag IS NULL))
       OR (clean_diag IS NOT NULL AND char_length(clean_diag)>256) THEN
        RAISE EXCEPTION 'Valid purchase outcome evidence required' USING ERRCODE='22023';
    END IF;
    SELECT person_id INTO actor_id FROM identity.identity_links WHERE provider_subject=subject;
    SELECT * INTO req FROM shopping.requests WHERE id=target_request_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Shopping request missing' USING ERRCODE='PT409'; END IF;
    SELECT * INTO attempt FROM shopping.purchase_attempts
      WHERE command_id=target_command_id AND request_id=req.id FOR UPDATE;
    IF NOT FOUND OR attempt.expected_revision IS NULL THEN
        RAISE EXCEPTION 'Purchase intent required' USING ERRCODE='PT409';
    END IF;
    SELECT * INTO event FROM shopping.purchase_events WHERE attempt_id=attempt.id AND status=outcome;
    IF FOUND THEN
        IF event.from_revision=expected_revision AND event.recorded_by=actor_id
           AND event.external_ref IS NOT DISTINCT FROM clean_ref AND event.diagnostic_code IS NOT DISTINCT FROM clean_diag THEN
            RETURN event.to_revision;
        END IF;
        RAISE EXCEPTION 'Purchase outcome has different input' USING ERRCODE='PT409';
    END IF;
    IF req.revision IS DISTINCT FROM expected_revision
       OR NOT ((req.state='purchasing' AND attempt.status='pending')
             OR (req.state='purchase_unknown' AND attempt.status='unknown' AND outcome<>'unknown')) THEN
        RAISE EXCEPTION 'Purchase outcome cannot be recorded' USING ERRCODE='PT409';
    END IF;
    next_state := CASE outcome WHEN 'confirmed' THEN 'purchased' WHEN 'failed' THEN 'accepted' ELSE 'purchase_unknown' END;
    INSERT INTO shopping.purchase_events(attempt_id,status,from_revision,to_revision,external_ref,diagnostic_code,recorded_by)
    VALUES(attempt.id,outcome,req.revision,req.revision+1,clean_ref,clean_diag,actor_id);
    UPDATE shopping.purchase_attempts SET status=outcome,external_ref=clean_ref,diagnostic_code=clean_diag,
      updated_at=clock_timestamp() WHERE id=attempt.id;
    UPDATE shopping.requests SET state=next_state,
      purchase_ref=CASE WHEN outcome='confirmed' THEN clean_ref ELSE NULL END,
      revision=revision+1,updated_at=clock_timestamp() WHERE id=req.id;
    RETURN req.revision+1;
END;
$$;
-- +goose StatementEnd
GRANT EXECUTE ON FUNCTION shopping.record_purchase_outcome(uuid,bigint,bigint,uuid,text,text,text) TO scope_runtime;

-- Requoting an accepted request invalidates its consent. Unresolved attempts
-- cannot be replaced with new terms.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION shopping.issue_quote(
    subject uuid,target_request_id bigint,expected_revision bigint,quote_revision bigint,curr text,
    product_minor bigint,international_ship_minor bigint,duties_fees_minor bigint,local_delivery_minor bigint,expires_at timestamptz
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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

-- Internal references are available only to the sourcing capability.
-- +goose StatementBegin
CREATE FUNCTION shopping.operator_purchase(subject uuid,target_request_id bigint)
RETURNS TABLE(command_id uuid,status text,external_ref text,diagnostic_code text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
    IF NOT shopping.has_grant(subject,'sourcing_manage') THEN
        RAISE EXCEPTION 'Shopping sourcing access denied' USING ERRCODE='42501';
    END IF;
    RETURN QUERY SELECT a.command_id,a.status,a.external_ref,a.diagnostic_code
      FROM shopping.purchase_attempts a WHERE a.request_id=target_request_id AND a.expected_revision IS NOT NULL
      ORDER BY a.id DESC LIMIT 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.operator_purchase(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION shopping.operator_purchase(uuid,bigint) TO scope_runtime;
