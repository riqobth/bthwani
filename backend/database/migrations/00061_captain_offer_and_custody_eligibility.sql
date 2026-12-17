-- +goose Up
-- Membership governs Store work until physical pickup. Once in custody,
-- only the active holder keeps the destination and proof until receipt.
CREATE OR REPLACE VIEW fulfillment.captain_tasks AS
    SELECT l.provider_subject, o.id AS order_id, o.store_id, d.stage, o.revision
    FROM fulfillment.deliveries d
    JOIN commerce.orders o ON o.id = d.order_id
    JOIN merchants.store_owners so ON so.store_id = o.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id
    JOIN fulfillment.captains c ON c.active
    LEFT JOIN fulfillment.memberships ms ON ms.person_id = c.person_id
        AND ms.store_id = o.store_id AND ms.active
    JOIN identity.identity_links l ON l.person_id = c.person_id
    WHERE o.status = 'ready' AND c.person_id NOT IN (o.customer_person_id,m.person_id)
      AND (o.delivery_source = 'bthwani' OR ms.person_id IS NOT NULL
           OR (d.stage = 'picked_up' AND d.captain_id = c.person_id))
      AND (d.captain_id = c.person_id OR
          (d.stage = 'offered' AND m.state = 'active'
           AND d.offer_expires_at > statement_timestamp()
           AND c.available_until > statement_timestamp()));

-- Lock the qualifying membership alongside the Captain for Store actions.
-- Platform work must never depend on an optional Store membership.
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
    ELSIF action IN ('claim','pickup','decline') THEN
        IF target_store IS NOT NULL OR actor = ord.customer_person_id OR actor = owner_person OR
           (task.captain_id IS DISTINCT FROM actor AND
             NOT (action = 'claim' AND task.stage IS NOT DISTINCT FROM 'offered') AND
             NOT (action = 'decline' AND ord.revision - 1 = expected AND EXISTS(
                 SELECT FROM fulfillment.events e WHERE e.order_id=target_order AND e.revision=ord.revision
                 AND e.actor_id=actor AND e.action='decline'
             ))) THEN RETURN 0; END IF;
        PERFORM 1 FROM fulfillment.captains c
        WHERE c.person_id=actor AND c.active
          AND (ord.delivery_source='bthwani' OR EXISTS (
              SELECT FROM fulfillment.memberships ms
              WHERE ms.person_id=c.person_id AND ms.store_id=ord.store_id AND ms.active
              FOR SHARE OF ms))
          AND (task.captain_id=actor OR action='decline' OR c.available_until > clock_timestamp())
        FOR SHARE OF c;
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
        IF ord.handover_method IS DISTINCT FROM 'delivery' THEN RETURN -1; END IF;
        IF NOT EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text)
           OR NOT EXISTS (SELECT FROM fulfillment.captains c
               LEFT JOIN fulfillment.memberships ms ON ms.person_id=c.person_id
                   AND ms.store_id=ord.store_id AND ms.active
               WHERE c.active AND c.person_id NOT IN (actor,owner_person)
                 AND c.available_until > clock_timestamp()
                 AND (ord.delivery_source='bthwani' OR ms.person_id IS NOT NULL))
        THEN RETURN -1; END IF;
        INSERT INTO fulfillment.deliveries(order_id,stage,offer_expires_at)
        VALUES (target_order,'offered',clock_timestamp() + offer_window)
        ON CONFLICT (order_id) DO UPDATE SET stage = 'offered', offer_expires_at = excluded.offer_expires_at;
    ELSIF action = 'withdraw' AND task.stage = 'offered' THEN
        UPDATE fulfillment.deliveries SET stage = 'withdrawn', offer_expires_at = NULL WHERE order_id = target_order;
    ELSIF action = 'claim' AND task.stage = 'offered' THEN
        IF ord.handover_method IS DISTINCT FROM 'delivery' THEN RETURN -1; END IF;
        UPDATE fulfillment.deliveries SET stage = 'assigned', captain_id = actor, offer_expires_at = NULL
        WHERE order_id = target_order AND offer_expires_at > clock_timestamp();
        IF NOT FOUND THEN RETURN -1; END IF;
    ELSIF action = 'decline' AND task.stage = 'assigned' THEN
        UPDATE fulfillment.deliveries SET stage='withdrawn', captain_id=NULL, offer_expires_at=NULL
        WHERE order_id=target_order;
    ELSIF action = 'reoffer' AND task.stage IN ('assigned','authorized') THEN
        IF ord.handover_method = 'delivery' THEN
            UPDATE fulfillment.deliveries SET stage = 'offered', captain_id = NULL,
                offer_expires_at = clock_timestamp() + offer_window WHERE order_id = target_order;
        ELSE
            UPDATE fulfillment.deliveries SET stage = 'withdrawn', captain_id = NULL,
                offer_expires_at = NULL WHERE order_id = target_order;
        END IF;
    ELSIF action = 'authorize' AND task.stage = 'assigned' THEN
        PERFORM 1 FROM fulfillment.captains c
        WHERE c.person_id=task.captain_id AND c.active
          AND (ord.delivery_source='bthwani' OR EXISTS (
              SELECT FROM fulfillment.memberships ms
              WHERE ms.person_id=c.person_id AND ms.store_id=ord.store_id AND ms.active
              FOR SHARE OF ms))
        FOR SHARE OF c;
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

-- +goose Down
-- Do not restore obsolete access rules.
