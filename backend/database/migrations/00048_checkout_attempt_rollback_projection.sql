-- +goose Up
-- Keep the reviewed intent immutable. A rollback binary can recover the
-- request identity and close it, but the exact write guard still rejects a
-- reservation based on a projection missing reviewed handover terms.
-- +goose StatementBegin
CREATE FUNCTION commerce.active_checkout_attempt(subject uuid, include_handover boolean)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT COALESCE((
        SELECT CASE WHEN include_handover THEN a.reviewed_body
                    ELSE a.reviewed_body - 'handoverMethod' - 'deliveryDestination' END
        FROM commerce.checkout_attempts a
        JOIN identity.identity_links l ON l.person_id = a.customer_person_id
        WHERE l.provider_subject = subject AND NOT a.closed
    ), 'null'::jsonb);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.active_checkout_attempt(uuid,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.active_checkout_attempt(uuid,boolean) TO scope_runtime;

-- The pre-handover binary still calls the original one-argument signature.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.active_checkout_attempt(subject uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT commerce.active_checkout_attempt(subject, false);
$$;
-- +goose StatementEnd
