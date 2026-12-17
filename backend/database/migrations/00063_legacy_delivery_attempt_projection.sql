-- +goose Up
-- Clients without handover support cannot interpret a delivery source alone.
-- Keep the original reviewed command intact for reconciliation and retries.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.active_checkout_attempt(subject uuid, include_handover boolean)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT COALESCE((
        SELECT CASE WHEN include_handover THEN a.reviewed_body
                    ELSE a.reviewed_body - 'handoverMethod' - 'deliveryDestination' - 'deliverySource' END
        FROM commerce.checkout_attempts a
        JOIN identity.identity_links l ON l.person_id = a.customer_person_id
        WHERE l.provider_subject = subject AND NOT a.closed
        ORDER BY a.request_id LIMIT 1
    ), 'null'::jsonb);
$$;
-- +goose StatementEnd

-- +goose Down
-- Retain compatible read behavior for older clients.
