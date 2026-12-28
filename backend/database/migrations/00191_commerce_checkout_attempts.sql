-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION commerce.active_checkout_attempt(subject uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT commerce.active_checkout_attempt(subject, false);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.active_checkout_attempt(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.active_checkout_attempt(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.active_checkout_attempt(subject uuid, include_handover boolean) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT COALESCE((
        SELECT CASE WHEN include_handover THEN a.reviewed_body
                    ELSE a.reviewed_body - 'handoverMethod' - 'deliveryDestination' - 'deliverySource' - 'pickupSelection' END
        FROM commerce.checkout_attempts a
        JOIN identity.identity_links l ON l.person_id = a.customer_person_id
        WHERE l.provider_subject = subject AND NOT a.closed
        ORDER BY a.request_id LIMIT 1
    ), 'null'::jsonb);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.active_checkout_attempt(subject uuid, include_handover boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.active_checkout_attempt(subject uuid, include_handover boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.close_checkout_attempt(subject uuid, request_key uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION commerce.close_checkout_attempt(subject uuid, request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.close_checkout_attempt(subject uuid, request_key uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.guard_checkout_attempt(subject uuid, request_key uuid, reviewed jsonb) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
    -- An attached source must be present in the durable reviewed intent.
    IF reviewed ? 'campaignId' THEN RETURN -1; END IF;
    -- Allow unchanged historical replay even while a new attempt is active.
    IF EXISTS(SELECT FROM commerce.orders WHERE request_id=request_key AND customer_person_id=person) THEN RETURN 1; END IF;
    IF EXISTS(SELECT FROM commerce.checkout_attempts WHERE customer_person_id=person AND NOT closed
        AND (reviewed_body->>'storeId'=reviewed->>'storeId' OR reviewed_body->>'storeId' IS NULL)) THEN RETURN -1; END IF;
    RETURN 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.guard_checkout_attempt(subject uuid, request_key uuid, reviewed jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.guard_checkout_attempt(subject uuid, request_key uuid, reviewed jsonb) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.list_checkout_attempts(subject uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(a.reviewed_body ORDER BY a.request_id),'[]'::jsonb)
    FROM commerce.checkout_attempts a
    JOIN identity.identity_links l ON l.person_id=a.customer_person_id
    WHERE l.provider_subject=subject AND NOT a.closed;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.list_checkout_attempts(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.list_checkout_attempts(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.save_checkout_attempt(subject uuid, request_key uuid, reviewed jsonb) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE person bigint; target_store text := reviewed->>'storeId'; existing commerce.checkout_attempts%ROWTYPE;
BEGIN
    IF target_store IS NULL OR target_store !~ '^[1-9][0-9]{0,15}$' THEN RETURN -1; END IF;
    SELECT l.person_id INTO person FROM identity.identity_links l
    JOIN identity.people p ON p.id=l.person_id
    WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;
    SELECT * INTO existing FROM commerce.checkout_attempts WHERE request_id=request_key;
    IF FOUND THEN
        IF existing.customer_person_id=person AND NOT existing.closed AND existing.reviewed_body=reviewed THEN RETURN 1; END IF;
        RETURN -1;
    END IF;
    IF EXISTS(SELECT FROM commerce.checkout_attempts WHERE customer_person_id=person AND NOT closed
                  AND (reviewed_body->>'storeId'=target_store OR reviewed_body->>'storeId' IS NULL))
       OR (SELECT count(*) FROM commerce.checkout_attempts WHERE customer_person_id=person AND NOT closed)>=20
       OR EXISTS(SELECT FROM commerce.orders WHERE request_id=request_key) THEN RETURN -1; END IF;
    INSERT INTO commerce.checkout_attempts(request_id,customer_person_id,reviewed_body)
    VALUES(request_key,person,reviewed);
    RETURN 1;
EXCEPTION WHEN unique_violation THEN RETURN -1;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.save_checkout_attempt(subject uuid, request_key uuid, reviewed jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.save_checkout_attempt(subject uuid, request_key uuid, reviewed jsonb) TO scope_runtime;
