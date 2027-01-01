-- +goose Up
-- Customer order lists expose only whether a current proposal needs review.
-- +goose StatementBegin
CREATE FUNCTION commerce.customer_delivery_reschedule_pending(subject uuid, target bigint) RETURNS boolean
    LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
    SELECT coalesce((
        SELECT commerce.order_delivery_reschedule_json(p)->>'state' = 'pending'
        FROM commerce.orders o
        JOIN identity.identity_links l ON l.person_id = o.customer_person_id
        JOIN commerce.order_delivery_reschedule_proposals p ON p.order_id = o.id
        WHERE l.provider_subject = subject AND o.id = target
          AND o.handover_method = 'delivery' AND o.status IN ('pending','accepted','ready')
        ORDER BY p.expected_revision DESC, p.created_at DESC, p.id DESC
        LIMIT 1
    ), false);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.customer_delivery_reschedule_pending(subject uuid, target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.customer_delivery_reschedule_pending(subject uuid, target bigint) TO scope_runtime;
