-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION commerce.customer_order_qualification(subject uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'verifiedSuccessfulOrderCount', totals.verified_count,
        'requiresReview', CASE WHEN totals.verified_count = 3 THEN false ELSE EXISTS (
            SELECT FROM commerce.orders o
            WHERE o.customer_person_id=c.person_id AND o.status='completed'
              AND NOT finance.has_verified_order_payment(o.id)
        ) END
    )
    FROM identity.identity_links c
    CROSS JOIN LATERAL (
        SELECT count(*)::integer AS verified_count
        FROM (
            SELECT o.id FROM commerce.orders o
            WHERE o.customer_person_id=c.person_id AND o.status='completed'
              AND finance.has_verified_order_payment(o.id)
            LIMIT 3
        ) verified
    ) totals
    WHERE c.provider_subject=subject;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.customer_order_qualification(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.customer_order_qualification(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.customer_order_request(subject uuid, request_key uuid) RETURNS bigint
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT COALESCE((
        SELECT o.id FROM commerce.orders o
        JOIN identity.identity_links l ON l.person_id = o.customer_person_id
        WHERE l.provider_subject = subject AND o.request_id = request_key
    ), 0)::bigint;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.customer_order_request(subject uuid, request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.customer_order_request(subject uuid, request_key uuid) TO scope_runtime;
