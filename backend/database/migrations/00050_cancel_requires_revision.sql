-- +goose Up
-- Require a revision before consuming the order/stock/hold transition.
-- A missing revision must not enter the private cancellation state machine.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.cancel_and_restock(subject uuid, target_order bigint, expected bigint)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    current_order commerce.orders%ROWTYPE;
    cutoff timestamptz;
BEGIN
    SELECT o.* INTO current_order
    FROM commerce.orders o
    JOIN identity.identity_links l ON l.person_id = o.customer_person_id AND l.provider_subject = subject
    WHERE o.id = target_order
    FOR UPDATE OF o;
    IF NOT FOUND THEN RETURN 0; END IF;
    IF expected IS NULL THEN RETURN -1; END IF;

    IF current_order.revision <> expected THEN
        IF current_order.revision - 1 = expected AND current_order.status = 'cancelled' THEN
            RETURN current_order.revision;
        END IF;
        RETURN -1;
    END IF;

    IF current_order.status <> 'pending' THEN
        IF current_order.status <> 'ready' OR current_order.handover_method IS DISTINCT FROM 'delivery' THEN
            RETURN -1;
        END IF;
        -- Fulfillment transitions also hold this order lock. Do not release
        -- stock or funds if an offer is active or any Captain is committed.
        cutoff := clock_timestamp();
        IF EXISTS (
            SELECT FROM fulfillment.deliveries d
            WHERE d.order_id = target_order AND d.stage <> 'withdrawn'
              AND NOT (d.stage = 'offered' AND d.offer_expires_at IS NOT NULL AND d.offer_expires_at <= cutoff)
        ) THEN RETURN -1; END IF;
        -- A stale unclaimed offer no longer appears as live progress, but its
        -- historic offer and events remain. This rolls back with any release failure.
        UPDATE fulfillment.deliveries SET stage = 'withdrawn', offer_expires_at = NULL
        WHERE order_id = target_order AND stage = 'offered' AND offer_expires_at <= cutoff;
    END IF;

    PERFORM commerce.restore_order_stock(target_order);

    UPDATE commerce.orders
    SET status = 'cancelled', revision = revision + 1
    WHERE id = target_order;

    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd
