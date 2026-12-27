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
REVOKE ALL ON FUNCTION commerce.active_checkout_attempt(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.active_checkout_attempt(subject uuid) TO scope_runtime;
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
CREATE FUNCTION commerce.list_checkout_journeys(subject uuid, requested_limit integer) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    WITH owner AS (
        SELECT p.id AS person_id FROM identity.identity_links l
        JOIN identity.people p ON p.id=l.person_id
        WHERE l.provider_subject=subject LIMIT 1
    ), recent AS (
        SELECT j.id,j.customer_person_id,j.created_at FROM commerce.checkout_journeys j
        JOIN owner o ON o.person_id=j.customer_person_id
        ORDER BY j.created_at DESC,j.id DESC
        LIMIT least(greatest(coalesce(requested_limit,10),1),20)
    )
    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'journeyId',j.id,'createdAt',j.created_at,'stores',(
            SELECT coalesce(jsonb_agg(jsonb_build_object(
                'requestId',a.request_id,'storeId',(a.reviewed_body->>'storeId')::bigint,
                'state',CASE WHEN o.id IS NOT NULL THEN 'recorded' WHEN a.closed THEN 'closed' ELSE 'pending' END,
                'orderId',o.id
            ) ORDER BY a.request_id),'[]'::jsonb)
            FROM commerce.checkout_attempts a
            LEFT JOIN commerce.orders o ON o.request_id=a.request_id AND o.customer_person_id=a.customer_person_id
            WHERE a.journey_id=j.id
        )
    ) ORDER BY j.created_at DESC,j.id DESC),'[]'::jsonb)
    FROM recent j;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.list_checkout_journeys(subject uuid, requested_limit integer, before_journey uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    WITH owner AS (
        SELECT p.id AS person_id FROM identity.identity_links l
        JOIN identity.people p ON p.id=l.person_id
        WHERE l.provider_subject=subject LIMIT 1
    ), cursor_row AS (
        SELECT j.created_at,j.id FROM commerce.checkout_journeys j
        JOIN owner o ON o.person_id=j.customer_person_id
        WHERE j.id=before_journey
    ), recent AS (
        SELECT j.id,j.customer_person_id,j.created_at FROM commerce.checkout_journeys j
        JOIN owner o ON o.person_id=j.customer_person_id
        WHERE before_journey IS NULL OR (j.created_at,j.id)<(SELECT created_at,id FROM cursor_row)
        ORDER BY j.created_at DESC,j.id DESC
        LIMIT least(greatest(coalesce(requested_limit,10),1),20)
    )
    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'journeyId',j.id,'createdAt',j.created_at,'stores',(
            SELECT coalesce(jsonb_agg(jsonb_build_object(
                'requestId',a.request_id,'storeId',(a.reviewed_body->>'storeId')::bigint,
                'state',CASE WHEN o.id IS NOT NULL THEN 'recorded' WHEN a.closed THEN 'closed' ELSE 'pending' END,
                'orderId',o.id
            ) ORDER BY a.request_id),'[]'::jsonb)
            FROM commerce.checkout_attempts a
            LEFT JOIN commerce.orders o ON o.request_id=a.request_id AND o.customer_person_id=a.customer_person_id
            WHERE a.journey_id=j.id
        )
    ) ORDER BY j.created_at DESC,j.id DESC),'[]'::jsonb)
    FROM recent j;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.list_checkout_journeys(subject uuid, requested_limit integer) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.list_checkout_journeys(subject uuid, requested_limit integer) TO scope_runtime;
REVOKE ALL ON FUNCTION commerce.list_checkout_journeys(subject uuid, requested_limit integer, before_journey uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.list_checkout_journeys(subject uuid, requested_limit integer, before_journey uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.read_checkout_journey(subject uuid, journey_key uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce((
        SELECT jsonb_build_object('journeyId',j.id,'stores',(
            SELECT coalesce(jsonb_agg(jsonb_build_object(
                'requestId',a.request_id,'storeId',(a.reviewed_body->>'storeId')::bigint,
                'state',CASE WHEN o.id IS NOT NULL THEN 'recorded' WHEN a.closed THEN 'closed' ELSE 'pending' END,
                'orderId',o.id
            ) ORDER BY a.request_id),'[]'::jsonb)
            FROM commerce.checkout_attempts a
            LEFT JOIN commerce.orders o ON o.request_id=a.request_id AND o.customer_person_id=a.customer_person_id
            WHERE a.journey_id=j.id
        )) FROM commerce.checkout_journeys j
        JOIN identity.identity_links l ON l.person_id=j.customer_person_id
        WHERE l.provider_subject=subject AND (journey_key IS NULL OR j.id=journey_key)
        ORDER BY j.created_at DESC,j.id DESC LIMIT 1
    ),'null'::jsonb);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.read_checkout_journey(subject uuid, journey_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.read_checkout_journey(subject uuid, journey_key uuid) TO scope_runtime;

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

-- +goose StatementBegin
CREATE FUNCTION commerce.save_checkout_journey_store(subject uuid, journey_key uuid, request_key uuid, reviewed jsonb) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; existing_journey uuid; result bigint;
BEGIN
    IF journey_key IS NULL OR journey_key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN -1; END IF;
    SELECT l.person_id INTO person FROM identity.identity_links l
    JOIN identity.people p ON p.id=l.person_id
    WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;
    IF EXISTS (SELECT FROM commerce.checkout_journeys WHERE id=journey_key AND customer_person_id<>person) THEN RETURN -1; END IF;
    SELECT journey_id INTO existing_journey FROM commerce.checkout_attempts WHERE request_id=request_key AND customer_person_id=person;
    IF existing_journey IS DISTINCT FROM journey_key THEN
        IF existing_journey IS NOT NULL OR (SELECT count(*) FROM commerce.checkout_attempts WHERE journey_id=journey_key)>=40 THEN RETURN -1; END IF;
    END IF;
    result := commerce.save_checkout_attempt(subject,request_key,reviewed);
    IF result<>1 THEN RETURN result; END IF;
    INSERT INTO commerce.checkout_journeys(id,customer_person_id) VALUES(journey_key,person) ON CONFLICT (id) DO NOTHING;
    -- Roll back even an earlier successful child save if concurrent ownership
    -- of this client-chosen group key belongs to another Person.
    IF NOT EXISTS (SELECT FROM commerce.checkout_journeys WHERE id=journey_key AND customer_person_id=person) THEN
        RAISE unique_violation;
    END IF;
    UPDATE commerce.checkout_attempts SET journey_id=journey_key
    WHERE request_id=request_key AND customer_person_id=person AND journey_id IS NULL;
    RETURN 1;
EXCEPTION WHEN unique_violation THEN RETURN -1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.save_checkout_journey_store(subject uuid, journey_key uuid, request_key uuid, reviewed jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.save_checkout_journey_store(subject uuid, journey_key uuid, request_key uuid, reviewed jsonb) TO scope_runtime;
