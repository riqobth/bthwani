-- +goose Up
-- Use the existing review and receipt facts; no second inbox or stored status.
CREATE INDEX after_delivery_pending_orders_idx ON commerce.after_delivery_reviews(order_id) WHERE acknowledged_at IS NULL;
CREATE INDEX return_inspection_pending_orders_idx ON commerce.return_inspections(order_id) WHERE inspected_at IS NULL;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.store_order_page_ids(subject uuid,target_store bigint,requested_state text,before_id bigint)
RETURNS bigint[] LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    WITH owned AS MATERIALIZED (
        SELECT EXISTS (
            SELECT 1 FROM merchants.store_owners so
            JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
            JOIN identity.identity_links l ON l.person_id=m.person_id
            JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=so.store_id AND g.revoked_at IS NULL
            WHERE so.store_id=target_store AND l.provider_subject=subject
        ) AS allowed
    ), candidates AS (
        (SELECT o.id FROM commerce.orders o
        WHERE (SELECT allowed FROM owned) AND o.store_id=target_store AND (before_id IS NULL OR o.id<before_id)
          AND CASE requested_state
            WHEN 'all' THEN true
            WHEN 'active' THEN o.status IN ('pending','accepted','ready')
            WHEN 'past' THEN o.status IN ('completed','cancelled','rejected')
            ELSE false END
        ORDER BY o.id DESC LIMIT 21)
        UNION ALL
        (SELECT o.id FROM commerce.orders o
        JOIN (
            SELECT order_id FROM commerce.after_delivery_reviews WHERE acknowledged_at IS NULL
            UNION
            SELECT order_id FROM commerce.return_inspections WHERE inspected_at IS NULL
        ) pending ON pending.order_id=o.id
        WHERE requested_state='follow_up' AND (SELECT allowed FROM owned)
          AND o.store_id=target_store AND o.status='completed' AND (before_id IS NULL OR o.id<before_id)
        ORDER BY o.id DESC LIMIT 21)
    )
    SELECT coalesce(array_agg(page.id ORDER BY page.id DESC),'{}'::bigint[])
    FROM (SELECT id FROM candidates ORDER BY id DESC LIMIT 21) page;
$$;
-- +goose StatementEnd
