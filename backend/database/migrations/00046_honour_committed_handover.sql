-- +goose Up
-- Store availability governs new reservations and unbound legacy orders.
-- Replacing transition functions preserves existing order and ledger data.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.transition(subject uuid, target_order bigint, expected bigint,
                                       action text, target_store bigint)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    ord commerce.orders%ROWTYPE;
    task fulfillment.deliveries%ROWTYPE;
    actor bigint;
    owner_person bigint;
    next_revision bigint;
    offer_window constant interval := interval '5 minutes';
BEGIN
    IF expected IS NULL OR expected < 1 OR action IS NULL THEN RETURN -1; END IF;
    SELECT person_id INTO actor FROM identity.identity_links
    WHERE provider_subject = subject FOR SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT * INTO ord FROM commerce.orders WHERE id = target_order FOR UPDATE;
    IF NOT FOUND THEN RETURN 0; END IF;
    SELECT * INTO task FROM fulfillment.deliveries WHERE order_id = target_order;
    SELECT m.person_id INTO owner_person FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id = so.merchant_id
    WHERE so.store_id = ord.store_id AND m.state = 'active' FOR SHARE OF so,m;
    IF NOT FOUND AND action NOT IN ('receive','pickup') THEN RETURN 0; END IF;

    IF action IN ('authorize','reoffer') THEN
        IF target_store IS DISTINCT FROM ord.store_id OR actor IS DISTINCT FROM owner_person THEN RETURN 0; END IF;
        PERFORM 1 FROM identity.store_access_grants WHERE store_id = target_store
            AND person_id = actor AND revoked_at IS NULL FOR SHARE;
        IF NOT FOUND THEN RETURN 0; END IF;
    ELSIF action IN ('request','withdraw','receive') THEN
        IF actor <> ord.customer_person_id OR target_store IS NOT NULL THEN RETURN 0; END IF;
    ELSIF action IN ('claim','pickup') THEN
        IF target_store IS NOT NULL OR actor = ord.customer_person_id OR actor = owner_person OR
           (task.captain_id IS DISTINCT FROM actor AND
             (action <> 'claim' OR task.stage IS DISTINCT FROM 'offered')) THEN RETURN 0; END IF;
        PERFORM 1 FROM fulfillment.captains c JOIN fulfillment.memberships ms ON ms.person_id = c.person_id
        WHERE c.person_id = actor AND c.active AND ms.store_id = ord.store_id AND ms.active
          AND (task.captain_id = actor OR c.available_until > clock_timestamp())
        FOR SHARE OF c,ms;
        IF NOT FOUND THEN RETURN 0; END IF;
    ELSE
        RETURN -1;
    END IF;

    IF ord.revision <> expected THEN
        IF ord.revision - 1 = expected AND EXISTS (
            SELECT FROM fulfillment.events e WHERE e.order_id = target_order AND e.revision = ord.revision
            AND e.actor_id = actor AND e.action = $4
        ) THEN RETURN ord.revision; END IF;
        RETURN -1;
    END IF;

    IF ord.status <> 'ready' THEN RETURN -1; END IF;

    IF action = 'request' AND (task.order_id IS NULL OR task.stage = 'withdrawn' OR
       (task.stage = 'offered' AND task.offer_expires_at <= clock_timestamp())) THEN
        IF ord.handover_method = 'pickup' THEN
            RETURN -1;
        END IF;
        -- Explicit delivery was checked when the order was reserved. Only
        -- legacy orders are still choosing a method against current settings.
        IF ord.handover_method IS NULL THEN
            PERFORM 1 FROM merchants.store_availability sa
            WHERE sa.store_id = ord.store_id AND sa.delivery_enabled FOR SHARE;
            IF NOT FOUND THEN RETURN -1; END IF;
        END IF;
        IF NOT EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text)
           OR NOT EXISTS (SELECT FROM fulfillment.memberships ms JOIN fulfillment.captains c USING (person_id)
               WHERE ms.store_id = ord.store_id AND ms.active AND c.active
               AND c.person_id NOT IN (actor,owner_person) AND c.available_until > clock_timestamp())
        THEN RETURN -1; END IF;
        INSERT INTO fulfillment.deliveries(order_id,stage,offer_expires_at)
        VALUES (target_order,'offered',clock_timestamp() + offer_window)
        ON CONFLICT (order_id) DO UPDATE SET stage = 'offered', offer_expires_at = excluded.offer_expires_at;
    ELSIF action = 'withdraw' AND task.stage = 'offered' THEN
        UPDATE fulfillment.deliveries SET stage = 'withdrawn', offer_expires_at = NULL WHERE order_id = target_order;
    ELSIF action = 'claim' AND task.stage = 'offered' THEN
        UPDATE fulfillment.deliveries SET stage = 'assigned', captain_id = actor, offer_expires_at = NULL
        WHERE order_id = target_order AND offer_expires_at > clock_timestamp();
        IF NOT FOUND THEN RETURN -1; END IF;
    ELSIF action = 'reoffer' AND task.stage = 'assigned' THEN
        UPDATE fulfillment.deliveries SET stage = 'offered', captain_id = NULL,
            offer_expires_at = clock_timestamp() + offer_window WHERE order_id = target_order;
    ELSIF action = 'authorize' AND task.stage = 'assigned' THEN
        PERFORM 1 FROM fulfillment.captains c JOIN fulfillment.memberships ms USING (person_id)
        WHERE c.person_id = task.captain_id AND c.active AND ms.store_id = ord.store_id AND ms.active
        FOR SHARE OF c,ms;
        IF NOT FOUND THEN RETURN -1; END IF;
        UPDATE fulfillment.deliveries SET stage = 'authorized' WHERE order_id = target_order;
    ELSIF action = 'pickup' AND task.stage = 'authorized' THEN
        UPDATE fulfillment.deliveries SET stage = 'picked_up' WHERE order_id = target_order;
    ELSIF action = 'receive' AND task.stage = 'picked_up' THEN
        UPDATE fulfillment.deliveries SET stage = 'delivered' WHERE order_id = target_order;
    ELSE
        RETURN -1;
    END IF;
    next_revision := commerce.advance_delivery(target_order, action = 'receive');
    INSERT INTO fulfillment.events(order_id,revision,actor_id,action)
    VALUES (target_order,next_revision,actor,action);
    RETURN next_revision;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.transition_store_order(subject uuid, target_store bigint, target_order bigint, expected bigint, action text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    result bigint;
    needs_pickup boolean;
    blocked_delivery boolean;
BEGIN
    IF action IN ('authorize','reoffer') THEN
        RETURN fulfillment.transition(subject,target_order,expected,action,target_store);
    END IF;
    IF action = 'complete' THEN
        SELECT o.status = 'ready' AND o.total_minor > 0 AND o.handover_method IS NULL,
               o.handover_method = 'delivery'
        INTO needs_pickup, blocked_delivery
        FROM commerce.orders o JOIN commerce.store_orders s ON s.id = o.id
        WHERE o.id = target_order AND s.store_id = target_store AND s.provider_subject = subject FOR UPDATE OF o;
        IF NOT FOUND THEN RETURN 0; END IF;
        IF blocked_delivery THEN RETURN -1; END IF;
        -- Paid orders without a declared handover method choose at fulfilment.
        -- Explicit pickup and free pickup were committed at checkout.
        -- Completed retries still reach replay.
        IF needs_pickup THEN
            PERFORM 1 FROM merchants.store_availability
            WHERE store_id = target_store AND pickup_enabled FOR SHARE;
            IF NOT FOUND THEN RETURN -1; END IF;
        END IF;
        IF EXISTS (SELECT FROM fulfillment.deliveries WHERE order_id = target_order AND stage <> 'withdrawn') THEN RETURN -1; END IF;
    END IF;
    result := commerce.apply_store_transition(subject, target_store, target_order, expected, action);
    IF result > 0 AND action = 'reject' THEN
        PERFORM finance.release_if_held(subject, target_order);
    END IF;
    RETURN result;
END;
$$;
-- +goose StatementEnd
