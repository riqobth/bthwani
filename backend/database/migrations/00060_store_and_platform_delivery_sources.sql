-- +goose Up
ALTER TABLE commerce.orders
    ADD COLUMN delivery_source text
        CHECK (delivery_source IS NULL OR delivery_source IN ('bthwani', 'store'));
UPDATE commerce.orders SET delivery_source = 'store' WHERE handover_method = 'delivery';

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
           o.delivery_source
    FROM commerce.orders o
    JOIN identity.identity_links l ON l.person_id = o.customer_person_id
    LEFT JOIN fulfillment.delivery_progress d ON d.order_id = o.id;

CREATE OR REPLACE VIEW commerce.store_orders AS
    SELECT l.provider_subject, o.id, o.store_id, o.status, o.currency, o.total_minor, o.revision,
           coalesce(d.stage,'')::text AS delivery_status,
           o.handover_method, o.delivery_service_area_id, o.delivery_city_name,
           o.delivery_service_area_name, o.delivery_address, o.recipient_name,
           o.delivery_source
    FROM commerce.orders o
    JOIN merchants.store_owners so ON so.store_id = o.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = o.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    LEFT JOIN fulfillment.delivery_progress d ON d.order_id = o.id;

-- Keep the selected source immutable across retries of the same order identity.
-- The existing commerce writer still owns price, stock, payment, and order creation.
-- +goose StatementBegin
CREATE FUNCTION commerce.create_order_with_delivery_source(
    subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[],
    handover_method text, service_area_id bigint, delivery_address text, recipient_name text,
    requested_source text
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    existing_order bigint;
    order_id bigint;
    existing_source text;
BEGIN
    IF requested_source IS NOT NULL AND requested_source NOT IN ('bthwani', 'store') THEN RETURN -2; END IF;
    IF handover_method = 'delivery' AND requested_source IS NULL THEN RETURN -2; END IF;
    IF handover_method IS DISTINCT FROM 'delivery' AND requested_source IS NOT NULL THEN RETURN -2; END IF;

    -- Match create_order's Person lock before checking or reusing the request identity.
    PERFORM 1 FROM identity.identity_links l
    JOIN identity.people p ON p.id = l.person_id
    WHERE l.provider_subject = subject
    FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;

    existing_order := commerce.customer_order_request(subject, request_key);
    order_id := commerce.create_order(subject, target_store, request_key, item_ids, quantities,
        handover_method, service_area_id, delivery_address, recipient_name);
    IF order_id <= 0 OR requested_source IS NULL THEN RETURN order_id; END IF;

    IF existing_order > 0 THEN
        SELECT o.delivery_source INTO existing_source FROM commerce.orders o WHERE o.id = order_id;
        IF existing_source IS DISTINCT FROM requested_source THEN RETURN -1; END IF;
    ELSE
        UPDATE commerce.orders o SET delivery_source = requested_source
        WHERE o.id = order_id AND o.handover_method = 'delivery';
        IF NOT FOUND THEN RETURN -1; END IF;
    END IF;
    RETURN order_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_with_delivery_source(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.create_order_with_delivery_source(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text,text) TO scope_runtime;

-- Store-affiliated offers stay store-scoped. BTHWANI Captain offers use the
-- active platform Captain pool, with the same privacy and availability gates.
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
      AND (d.captain_id = c.person_id OR
          (d.stage = 'offered' AND c.available_until > statement_timestamp()
           AND (o.delivery_source = 'bthwani' OR ms.person_id IS NOT NULL)));
GRANT SELECT ON fulfillment.captain_tasks TO scope_runtime;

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
        LEFT JOIN fulfillment.memberships ms ON ms.person_id=c.person_id
            AND ms.store_id=ord.store_id AND ms.active
        WHERE c.person_id=actor AND c.active
          AND (ord.delivery_source='bthwani' OR ms.person_id IS NOT NULL)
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
        LEFT JOIN fulfillment.memberships ms ON ms.person_id=c.person_id
            AND ms.store_id=ord.store_id AND ms.active
        WHERE c.person_id=task.captain_id AND c.active
          AND (ord.delivery_source='bthwani' OR ms.person_id IS NOT NULL)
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
-- Source choice is retained on orders and cannot be safely inferred away.
