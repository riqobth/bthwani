-- +goose Up
-- Read the existing owner-scoped request identity; never create an order
-- or expose request IDs through the Store projection.
-- +goose StatementBegin
CREATE FUNCTION commerce.customer_order_request(subject uuid, request_key uuid)
RETURNS bigint LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT COALESCE((
        SELECT o.id FROM commerce.orders o
        JOIN identity.identity_links l ON l.person_id = o.customer_person_id
        WHERE l.provider_subject = subject AND o.request_id = request_key
    ), 0)::bigint;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.customer_order_request(uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.customer_order_request(uuid,uuid) TO scope_runtime;
