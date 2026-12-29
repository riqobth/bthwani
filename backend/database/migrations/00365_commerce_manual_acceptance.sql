-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION commerce.store_order_acceptance_ready(subject uuid, target_store bigint, target_order bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT EXISTS(SELECT FROM commerce.store_orders o WHERE o.provider_subject=subject
   AND o.store_id=target_store AND o.id=target_order AND finance.order_acceptance_ready(o.id)
   AND NOT inventory.has_expired_order_lots(o.id));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.store_order_acceptance_ready(subject uuid, target_store bigint, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.store_order_acceptance_ready(subject uuid, target_store bigint, target_order bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.apply_store_transition(subject uuid, target_store bigint, target_order bigint, expected bigint, action text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    required_status text;
    next_status text;
    current_order commerce.orders%ROWTYPE;
BEGIN
    CASE action
        WHEN 'accept' THEN
            required_status := 'pending';
            next_status := 'accepted';
        WHEN 'reject' THEN
            required_status := 'pending';
            next_status := 'rejected';
        WHEN 'mark_ready' THEN
            required_status := 'accepted';
            next_status := 'ready';
        WHEN 'complete' THEN
            required_status := 'ready';
            next_status := 'completed';
        ELSE
            RETURN -1;
    END CASE;

    SELECT o.* INTO current_order
    FROM commerce.orders o
    JOIN merchants.store_owners so ON so.store_id = o.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id AND l.provider_subject = subject
    JOIN identity.store_access_grants g ON g.store_id = o.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE o.store_id = target_store AND o.id = target_order
    FOR UPDATE OF o;
    IF NOT FOUND THEN RETURN 0; END IF;

    -- Recheck and hold the authorization facts after obtaining the order lock.
    PERFORM 1 FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
    JOIN identity.store_access_grants g ON g.store_id=so.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
    WHERE so.store_id=target_store FOR SHARE OF so,m,l,g;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF current_order.revision <> expected THEN
        IF current_order.revision - 1 = expected AND current_order.status = next_status THEN
            RETURN current_order.revision;
        END IF;
        RETURN -1;
    END IF;

    IF current_order.status <> required_status THEN
        RETURN -1;
    END IF;

    IF action = 'accept' AND (NOT finance.order_acceptance_ready(target_order)
      OR inventory.has_expired_order_lots(target_order)) THEN
        RETURN -1;
    END IF;

    IF action = 'reject' THEN
        PERFORM commerce.restore_order_stock(target_order);
    ELSIF action='complete' THEN
        PERFORM commerce.finish_order_stock(target_order,'consumed');
    END IF;

    UPDATE commerce.orders
    SET status = next_status, revision = revision + 1
    WHERE id = target_order;

    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.apply_store_transition(subject uuid, target_store bigint, target_order bigint, expected bigint, action text) FROM PUBLIC;
