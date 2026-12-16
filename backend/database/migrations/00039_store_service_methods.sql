-- +goose Up
-- Store service method availability (pickup vs delivery) belongs to Merchants,
-- while Fulfillment enforces delivery eligibility on new delivery requests
-- without blocking idempotent replay or progression of existing deliveries.
ALTER TABLE merchants.store_availability
    ADD COLUMN pickup_enabled boolean NOT NULL DEFAULT true,
    ADD COLUMN delivery_enabled boolean NOT NULL DEFAULT true,
    ADD CONSTRAINT store_availability_service_method_check CHECK (pickup_enabled OR delivery_enabled);

CREATE OR REPLACE VIEW merchants.owner_availability AS
    SELECT l.provider_subject, a.store_id, a.accepting_orders, a.pause_reason, a.revision,
           a.pickup_enabled, a.delivery_enabled
    FROM merchants.store_availability a
    JOIN merchants.store_owners o ON o.store_id = a.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = a.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL;

CREATE OR REPLACE VIEW merchants.published_stores AS
    SELECT s.id, s.name, d.city, d.address, d.activity, a.accepting_orders, a.pause_reason,
           a.pickup_enabled, a.delivery_enabled
    FROM merchants.store_drafts d
    JOIN merchants.stores s ON s.id = d.store_id
    JOIN merchants.store_owners o ON o.store_id = s.id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN merchants.store_availability a ON a.store_id = s.id
    WHERE d.stage = 'published';

DROP FUNCTION merchants.set_store_availability(uuid,bigint,bigint,boolean,text);

-- +goose StatementBegin
CREATE FUNCTION merchants.set_store_availability(
    subject uuid,
    target bigint,
    expected bigint,
    accepting boolean,
    reason text,
    pickup boolean,
    delivery boolean
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    current_row merchants.store_availability%ROWTYPE;
BEGIN
    IF expected IS NULL OR expected < 1 OR accepting IS NULL OR reason IS NULL OR
       pickup IS NULL OR delivery IS NULL OR (NOT pickup AND NOT delivery) OR
       char_length(reason) > 200 OR btrim(reason) <> reason OR (accepting AND reason <> '') THEN
        RETURN -3;
    END IF;

    PERFORM 1
    FROM identity.identity_links l
    JOIN merchants.merchants m ON m.person_id = l.person_id
    WHERE l.provider_subject = subject AND m.state = 'active'
    FOR SHARE OF m, l;
    IF NOT FOUND THEN RETURN -2; END IF;

    SELECT a.* INTO current_row
    FROM merchants.store_availability a
    JOIN merchants.store_owners o ON o.store_id = a.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = a.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject = subject AND a.store_id = target
    FOR UPDATE OF a FOR SHARE OF o, m, l, g;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF current_row.revision <> expected THEN
        RETURN -1;
    END IF;

    UPDATE merchants.store_availability
    SET accepting_orders = accepting,
        pause_reason = reason,
        pickup_enabled = pickup,
        delivery_enabled = delivery,
        revision = current_row.revision + 1,
        updated_at = now()
    WHERE store_id = target;

    RETURN current_row.revision + 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.set_store_availability(uuid,bigint,bigint,boolean,text,boolean,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION merchants.set_store_availability(uuid,bigint,bigint,boolean,text,boolean,boolean) TO scope_runtime;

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
    delivery_ok boolean;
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
        SELECT sa.delivery_enabled INTO delivery_ok
        FROM merchants.store_availability sa
        WHERE sa.store_id = ord.store_id
        FOR SHARE;
        IF NOT FOUND OR NOT delivery_ok
           OR NOT EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text)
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
