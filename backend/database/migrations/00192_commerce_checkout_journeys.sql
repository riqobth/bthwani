-- +goose Up
SET LOCAL check_function_bodies = off;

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
REVOKE ALL ON FUNCTION commerce.list_checkout_journeys(subject uuid, requested_limit integer) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.list_checkout_journeys(subject uuid, requested_limit integer) TO scope_runtime;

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
