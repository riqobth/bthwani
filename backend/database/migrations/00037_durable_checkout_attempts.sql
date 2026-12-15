-- +goose Up
-- Immutable reviewed intent is separate from an order and financial/stock effects.
-- Keep closed identities so delayed writes cannot create abandoned orders.
CREATE TABLE commerce.checkout_attempts (
    request_id uuid PRIMARY KEY,
    customer_person_id bigint NOT NULL REFERENCES identity.people(id),
    reviewed_body jsonb NOT NULL CHECK (jsonb_typeof(reviewed_body) = 'object'
        AND octet_length(reviewed_body::text) <= 65536
        AND reviewed_body->>'requestId' = request_id::text),
    closed boolean NOT NULL DEFAULT false
);
CREATE UNIQUE INDEX checkout_attempt_one_active ON commerce.checkout_attempts(customer_person_id) WHERE NOT closed;

-- +goose StatementBegin
CREATE FUNCTION commerce.save_checkout_attempt(subject uuid, request_key uuid, reviewed jsonb)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE person bigint; existing commerce.checkout_attempts%ROWTYPE;
BEGIN
    SELECT l.person_id INTO person FROM identity.identity_links l
    JOIN identity.people p ON p.id=l.person_id
    WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;
    SELECT * INTO existing FROM commerce.checkout_attempts WHERE request_id=request_key;
    IF FOUND THEN
        IF existing.customer_person_id=person AND NOT existing.closed AND existing.reviewed_body=reviewed THEN RETURN 1; END IF;
        RETURN -1;
    END IF;
    IF EXISTS(SELECT FROM commerce.checkout_attempts WHERE customer_person_id=person AND NOT closed)
       OR EXISTS(SELECT FROM commerce.orders WHERE request_id=request_key) THEN RETURN -1; END IF;
    INSERT INTO commerce.checkout_attempts(request_id,customer_person_id,reviewed_body)
    VALUES(request_key,person,reviewed);
    RETURN 1;
EXCEPTION WHEN unique_violation THEN RETURN -1;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION commerce.active_checkout_attempt(subject uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT COALESCE((SELECT a.reviewed_body FROM commerce.checkout_attempts a
    JOIN identity.identity_links l ON l.person_id=a.customer_person_id
    WHERE l.provider_subject=subject AND NOT a.closed),'null'::jsonb);
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION commerce.guard_checkout_attempt(subject uuid, request_key uuid, reviewed jsonb)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE person bigint; existing commerce.checkout_attempts%ROWTYPE;
BEGIN
    -- Same Person lock as create_order, held through the caller's transaction.
    SELECT l.person_id INTO person FROM identity.identity_links l
    JOIN identity.people p ON p.id=l.person_id
    WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;
    SELECT * INTO existing FROM commerce.checkout_attempts WHERE request_id=request_key;
    IF FOUND THEN
        IF existing.customer_person_id<>person OR existing.reviewed_body<>reviewed THEN RETURN -1; END IF;
        IF existing.closed AND NOT EXISTS(SELECT FROM commerce.orders
            WHERE request_id=request_key AND customer_person_id=person) THEN RETURN -1; END IF;
        RETURN 1;
    END IF;
    -- Allow unchanged historical replay even while a new attempt is active.
    IF EXISTS(SELECT FROM commerce.orders WHERE request_id=request_key AND customer_person_id=person) THEN RETURN 1; END IF;
    IF EXISTS(SELECT FROM commerce.checkout_attempts WHERE customer_person_id=person AND NOT closed) THEN RETURN -1; END IF;
    RETURN 1;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION commerce.close_checkout_attempt(subject uuid, request_key uuid)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE person bigint;
BEGIN
    SELECT l.person_id INTO person FROM identity.identity_links l
    JOIN identity.people p ON p.id=l.person_id
    WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;
    UPDATE commerce.checkout_attempts SET closed=true
    WHERE customer_person_id=person AND request_id=request_key;
    IF NOT FOUND THEN RETURN 0; END IF;
    RETURN 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.save_checkout_attempt(uuid,uuid,jsonb), commerce.active_checkout_attempt(uuid),
    commerce.guard_checkout_attempt(uuid,uuid,jsonb), commerce.close_checkout_attempt(uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.save_checkout_attempt(uuid,uuid,jsonb), commerce.active_checkout_attempt(uuid),
    commerce.guard_checkout_attempt(uuid,uuid,jsonb), commerce.close_checkout_attempt(uuid,uuid) TO scope_runtime;
