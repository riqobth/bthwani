-- A bounded, owner-scoped projection for Customer checkout recovery history.
-- Individual orders and attempts remain the authorities for each Store outcome.
-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION commerce.list_checkout_journeys(subject uuid, requested_limit integer)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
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
REVOKE ALL ON FUNCTION commerce.list_checkout_journeys(uuid,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.list_checkout_journeys(uuid,integer) TO scope_runtime;
