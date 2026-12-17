-- +goose Up
CREATE TABLE commerce.after_delivery_reviews (
    order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
    reason text NOT NULL CHECK (reason IN ('missing_item','wrong_item','damaged_item')),
    submitted_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    acknowledged_at timestamptz,
    acknowledged_by bigint REFERENCES identity.people(id),
    CHECK ((acknowledged_at IS NULL)=(acknowledged_by IS NULL)),
    CHECK (acknowledged_at IS NULL OR acknowledged_at>=submitted_at)
);
REVOKE ALL ON commerce.after_delivery_reviews FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.project_after_delivery_review(r commerce.after_delivery_reviews)
RETURNS jsonb LANGUAGE sql STABLE STRICT SET search_path=pg_catalog AS $$
    SELECT jsonb_build_object('orderId',r.order_id,'reason',r.reason,
        'submittedAt',r.submitted_at,'acknowledgedAt',r.acknowledged_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.project_after_delivery_review(commerce.after_delivery_reviews) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.request_after_delivery_review(subject uuid,target bigint,reported_reason text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE order_state text; review commerce.after_delivery_reviews%ROWTYPE;
BEGIN
    IF reported_reason IS NULL OR reported_reason NOT IN ('missing_item','wrong_item','damaged_item')
    THEN RETURN '400'::jsonb; END IF;

    SELECT o.status INTO order_state FROM commerce.orders o
    JOIN identity.identity_links l ON l.person_id=o.customer_person_id
    WHERE l.provider_subject=subject AND o.id=target FOR UPDATE OF o FOR SHARE OF l;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
    IF order_state<>'completed' THEN RETURN '409'::jsonb; END IF;

    INSERT INTO commerce.after_delivery_reviews(order_id,reason) VALUES(target,reported_reason)
    ON CONFLICT (order_id) DO NOTHING;
    SELECT * INTO STRICT review FROM commerce.after_delivery_reviews WHERE order_id=target;
    IF review.reason<>reported_reason THEN RETURN '409'::jsonb; END IF;
    RETURN commerce.project_after_delivery_review(review);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.ack_after_delivery_review(subject uuid,target_store bigint,target_order bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; review commerce.after_delivery_reviews%ROWTYPE;
BEGIN
    SELECT m.person_id INTO actor FROM commerce.orders o
    JOIN merchants.store_owners so ON so.store_id=o.store_id
    JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id
    JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
    WHERE o.id=target_order AND o.store_id=target_store AND o.status='completed' AND l.provider_subject=subject
    FOR SHARE OF o,so,m,l,g;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    SELECT * INTO review FROM commerce.after_delivery_reviews WHERE order_id=target_order FOR UPDATE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
    IF review.acknowledged_at IS NULL THEN
        UPDATE commerce.after_delivery_reviews
        SET acknowledged_at=greatest(clock_timestamp(),review.submitted_at),acknowledged_by=actor
        WHERE order_id=target_order RETURNING * INTO STRICT review;
    END IF;
    RETURN commerce.project_after_delivery_review(review);
END;
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION commerce.request_after_delivery_review(uuid,bigint,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION commerce.ack_after_delivery_review(uuid,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.request_after_delivery_review(uuid,bigint,text) TO scope_runtime;
GRANT EXECUTE ON FUNCTION commerce.ack_after_delivery_review(uuid,bigint,bigint) TO scope_runtime;

CREATE OR REPLACE VIEW commerce.customer_orders AS
    SELECT l.provider_subject, o.id, o.store_id, o.status, o.currency, o.total_minor, o.revision,
           coalesce(d.stage,'')::text AS delivery_status,
           CASE
             WHEN o.total_minor = 0 THEN 'not_required'
             WHEN EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_release:' || o.id::text) THEN 'released'
             WHEN EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_settle:' || o.id::text) THEN 'settled'
             WHEN EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || o.id::text) THEN 'held'
             ELSE 'unpaid'
           END AS payment_status,
           o.handover_method, o.delivery_service_area_id, o.delivery_city_name,
           o.delivery_service_area_name, o.delivery_address, o.recipient_name,
           o.delivery_source, pl.location AS pickup_location,
           CASE WHEN r.order_id IS NOT NULL THEN jsonb_build_object(
               'orderId',r.order_id,'reason',r.reason,'submittedAt',r.submitted_at,'acknowledgedAt',r.acknowledged_at) END AS after_delivery_review
    FROM commerce.orders o
    JOIN identity.identity_links l ON l.person_id = o.customer_person_id
    LEFT JOIN fulfillment.delivery_progress d ON d.order_id = o.id
    LEFT JOIN commerce.order_pickup_locations pl ON pl.order_id=o.id
    LEFT JOIN commerce.after_delivery_reviews r ON r.order_id=o.id;

CREATE OR REPLACE VIEW commerce.store_orders AS
    SELECT l.provider_subject, o.id, o.store_id, o.status, o.currency, o.total_minor, o.revision,
           coalesce(d.stage,'')::text AS delivery_status,
           o.handover_method, o.delivery_service_area_id, o.delivery_city_name,
           o.delivery_service_area_name, o.delivery_address, o.recipient_name,
           o.delivery_source, pl.location AS pickup_location,
           CASE WHEN r.order_id IS NOT NULL THEN jsonb_build_object(
               'orderId',r.order_id,'reason',r.reason,'submittedAt',r.submitted_at,'acknowledgedAt',r.acknowledged_at) END AS after_delivery_review
    FROM commerce.orders o
    JOIN merchants.store_owners so ON so.store_id = o.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = o.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    LEFT JOIN fulfillment.delivery_progress d ON d.order_id = o.id
    LEFT JOIN commerce.order_pickup_locations pl ON pl.order_id=o.id
    LEFT JOIN commerce.after_delivery_reviews r ON r.order_id=o.id;
