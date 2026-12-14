-- +goose Up
CREATE SCHEMA fulfillment;
GRANT USAGE ON SCHEMA fulfillment TO scope_runtime;

-- Admission and Store membership are independently revocable. Availability
-- gates new assignments only, never the existence of a custody obligation.
CREATE TABLE fulfillment.captains (
    person_id bigint PRIMARY KEY REFERENCES scope_probe.people,
    active boolean NOT NULL,
    available_until timestamptz
);
CREATE TABLE fulfillment.memberships (
    person_id bigint REFERENCES fulfillment.captains,
    store_id bigint REFERENCES merchants.store_owners,
    active boolean NOT NULL,
    PRIMARY KEY (person_id, store_id)
);
CREATE TABLE fulfillment.deliveries (
    order_id bigint PRIMARY KEY REFERENCES commerce.orders,
    captain_id bigint REFERENCES fulfillment.captains,
    stage text NOT NULL CHECK (stage IN ('withdrawn','offered','assigned','authorized','picked_up','delivered')),
    CHECK ((stage IN ('offered','withdrawn')) = (captain_id IS NULL))
);
CREATE TABLE fulfillment.events (
    order_id bigint REFERENCES fulfillment.deliveries,
    revision bigint NOT NULL,
    actor_id bigint NOT NULL REFERENCES scope_probe.people,
    action text NOT NULL,
    recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (order_id,revision)
);

CREATE OR REPLACE VIEW commerce.customer_orders AS
    SELECT l.provider_subject, o.id, o.store_id, o.status, o.currency, o.total_minor, o.revision,
           coalesce(d.stage,'') AS delivery_status
    FROM commerce.orders o
    JOIN scope_probe.identity_links l ON l.person_id = o.customer_person_id
    LEFT JOIN fulfillment.deliveries d ON d.order_id = o.id AND d.stage <> 'withdrawn';
CREATE OR REPLACE VIEW commerce.store_orders AS
    SELECT l.provider_subject, o.id, o.store_id, o.status, o.currency, o.total_minor, o.revision,
           coalesce(d.stage,'') AS delivery_status
    FROM commerce.orders o
    JOIN merchants.store_owners so ON so.store_id = o.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    JOIN scope_probe.identity_links l ON l.person_id = m.person_id
    JOIN scope_probe.grants g ON g.store_id = o.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    LEFT JOIN fulfillment.deliveries d ON d.order_id = o.id AND d.stage <> 'withdrawn';

-- No customer identity, address, purchase contents or amounts on the offer board.
CREATE VIEW fulfillment.captain_tasks AS
    SELECT l.provider_subject, o.id AS order_id, o.store_id, d.stage, o.revision
    FROM fulfillment.deliveries d
    JOIN commerce.orders o ON o.id = d.order_id
    JOIN merchants.store_owners so ON so.store_id = o.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id
    JOIN fulfillment.memberships ms ON ms.store_id = o.store_id AND ms.active
    JOIN fulfillment.captains c ON c.person_id = ms.person_id AND c.active
    JOIN scope_probe.identity_links l ON l.person_id = c.person_id
    WHERE o.status = 'ready' AND c.person_id NOT IN (o.customer_person_id,m.person_id)
      AND (d.captain_id = c.person_id OR
          (d.stage = 'offered' AND m.state = 'active' AND c.available_until > statement_timestamp()));
GRANT SELECT ON fulfillment.captain_tasks TO scope_runtime;

-- Only Commerce advances the shared revision and completes the order.
-- +goose StatementBegin
CREATE FUNCTION commerce.advance_delivery(target bigint, received boolean)
RETURNS bigint LANGUAGE sql SET search_path = pg_catalog AS $$
    UPDATE commerce.orders SET revision = revision + 1,
        status = CASE WHEN received THEN 'completed' ELSE status END
    WHERE id = target AND status = 'ready' RETURNING revision;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.advance_delivery(bigint,boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.transition(subject uuid, target_order bigint, expected bigint,
                                       action text, target_store bigint)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    ord commerce.orders%ROWTYPE;
    task fulfillment.deliveries%ROWTYPE;
    actor bigint;
    owner_person bigint;
    next_revision bigint;
BEGIN
    IF expected IS NULL OR expected < 1 OR action IS NULL THEN RETURN -1; END IF;
    SELECT person_id INTO actor FROM scope_probe.identity_links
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
        PERFORM 1 FROM scope_probe.grants WHERE store_id = target_store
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

    IF action = 'request' AND (task.order_id IS NULL OR task.stage = 'withdrawn') THEN
        IF NOT EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text)
           OR NOT EXISTS (SELECT FROM fulfillment.memberships ms JOIN fulfillment.captains c USING (person_id)
               WHERE ms.store_id = ord.store_id AND ms.active AND c.active
               AND c.person_id NOT IN (actor,owner_person) AND c.available_until > clock_timestamp())
        THEN RETURN -1; END IF;
        INSERT INTO fulfillment.deliveries(order_id,stage) VALUES (target_order,'offered')
        ON CONFLICT (order_id) DO UPDATE SET stage = 'offered';
    ELSIF action = 'withdraw' AND task.stage = 'offered' THEN
        UPDATE fulfillment.deliveries SET stage = 'withdrawn' WHERE order_id = target_order;
    ELSIF action = 'claim' AND task.stage = 'offered' THEN
        UPDATE fulfillment.deliveries SET stage = 'assigned', captain_id = actor WHERE order_id = target_order;
    ELSIF action = 'reoffer' AND task.stage = 'assigned' THEN
        UPDATE fulfillment.deliveries SET stage = 'offered', captain_id = NULL WHERE order_id = target_order;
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
REVOKE ALL ON FUNCTION fulfillment.transition(uuid,bigint,bigint,text,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.transition(uuid,bigint,bigint,text,bigint) TO scope_runtime;

-- Serialize a walk-in completion against a concurrent delivery request.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.transition_store_order(subject uuid, target_store bigint, target_order bigint, expected bigint, action text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    result bigint;
BEGIN
    IF action IN ('authorize','reoffer') THEN
        RETURN fulfillment.transition(subject,target_order,expected,action,target_store);
    END IF;
    IF action = 'complete' THEN
        PERFORM 1 FROM commerce.orders o JOIN commerce.store_orders s ON s.id = o.id
        WHERE o.id = target_order AND s.store_id = target_store AND s.provider_subject = subject FOR UPDATE OF o;
        IF NOT FOUND THEN RETURN 0; END IF;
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
