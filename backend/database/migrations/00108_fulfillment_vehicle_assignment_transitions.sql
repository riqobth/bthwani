-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.finish_vehicle_assignment(task_kind text, p_task_id bigint, p_reservation_id bigint, p_outcome text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    res fulfillment.vehicle_assignment_reservations;
    norm_outcome text := btrim(coalesce(p_outcome, ''));
BEGIN
    IF p_reservation_id IS NULL THEN
        -- Legacy task without reservation: mark inventory resolved if present.
        UPDATE fulfillment.legacy_active_task_inventory
        SET resolved_at = clock_timestamp()
        WHERE kind = task_kind AND task_id = p_task_id AND resolved_at IS NULL;
        RETURN;
    END IF;
    IF char_length(norm_outcome) NOT BETWEEN 1 AND 64 THEN
        RAISE EXCEPTION 'invalid release outcome' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO res FROM fulfillment.vehicle_assignment_reservations
    WHERE id = p_reservation_id FOR UPDATE;
    IF NOT FOUND OR res.kind <> task_kind OR res.task_id <> p_task_id THEN
        RAISE EXCEPTION 'reservation mismatch' USING ERRCODE = '40001';
    END IF;
    IF res.released_at IS NOT NULL THEN
        IF res.release_outcome <> norm_outcome THEN
            RAISE EXCEPTION 'conflicting reservation release outcome' USING ERRCODE = '40001';
        END IF;
        RETURN;
    END IF;
    UPDATE fulfillment.vehicle_assignment_reservations
    SET released_at = clock_timestamp(), release_outcome = norm_outcome
    WHERE id = p_reservation_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.finish_vehicle_assignment(task_kind text, p_task_id bigint, p_reservation_id bigint, p_outcome text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.transition_with_vehicle(subject uuid, target_order bigint, expected bigint, action text, target_store bigint, p_vehicle_id bigint, p_selection_revision bigint, p_identity_revision bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    ord commerce.orders%ROWTYPE;
    task fulfillment.deliveries%ROWTYPE;
    actor bigint;
    owner_person bigint;
    next_revision bigint;
    gate_active boolean;
    receipt jsonb;
    res_id bigint;
    offer_window constant interval := interval '5 minutes';
BEGIN
    IF expected IS NULL OR expected < 1 OR action IS NULL THEN RETURN -1; END IF;
    SELECT active INTO gate_active FROM fulfillment.vehicle_assignment_activation WHERE id = 1 FOR SHARE;
    SELECT person_id INTO actor FROM identity.identity_links
    WHERE provider_subject = subject FOR SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    -- Event actor foreign keys need a Person key-share lock. Take it
    -- before the order, as checkout already locks the Person first.
    PERFORM 1 FROM identity.people WHERE id = actor FOR KEY SHARE;

    SELECT * INTO ord FROM commerce.orders WHERE id = target_order FOR UPDATE;
    IF NOT FOUND THEN RETURN 0; END IF;
    SELECT * INTO task FROM fulfillment.deliveries WHERE order_id = target_order;
    SELECT m.person_id INTO owner_person FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id = so.merchant_id
    WHERE so.store_id = ord.store_id AND m.state = 'active' FOR SHARE OF so, m;
    IF NOT FOUND AND action NOT IN ('receive', 'pickup') THEN RETURN 0; END IF;

    IF action IN ('authorize', 'reoffer') THEN
        IF target_store IS DISTINCT FROM ord.store_id OR actor IS DISTINCT FROM owner_person THEN RETURN 0; END IF;
        PERFORM 1 FROM identity.store_access_grants WHERE store_id = target_store
            AND person_id = actor AND revoked_at IS NULL FOR SHARE;
        IF NOT FOUND THEN RETURN 0; END IF;
    ELSIF action IN ('request', 'withdraw', 'receive') THEN
        IF actor <> ord.customer_person_id OR target_store IS NOT NULL THEN RETURN 0; END IF;
    ELSIF action IN ('claim', 'pickup', 'decline') THEN
        IF target_store IS NOT NULL OR actor = ord.customer_person_id OR actor = owner_person OR
           (task.captain_id IS DISTINCT FROM actor AND
             NOT (action = 'claim' AND task.stage IS NOT DISTINCT FROM 'offered'
                  AND (task.target_captain_id IS NULL OR task.target_captain_id = actor)) AND
             NOT (action = 'decline' AND task.stage IS NOT DISTINCT FROM 'offered'
                  AND task.target_captain_id IS NOT NULL AND task.target_captain_id = actor) AND
             NOT (action = 'decline' AND ord.revision - 1 = expected AND EXISTS(
                 SELECT FROM fulfillment.events e WHERE e.order_id = target_order AND e.revision = ord.revision
                 AND e.actor_id = actor AND e.action = 'decline'
             ))) THEN RETURN 0; END IF;
        PERFORM 1 FROM fulfillment.captains c
        WHERE c.person_id = actor AND c.active
          AND (ord.delivery_source = 'bthwani' OR EXISTS (
              SELECT FROM fulfillment.memberships ms
              WHERE ms.person_id = c.person_id AND ms.store_id = ord.store_id AND ms.active
              FOR SHARE OF ms))
          AND (task.captain_id = actor OR action = 'decline' OR c.available_until > clock_timestamp())
        FOR SHARE OF c;
        IF NOT FOUND THEN RETURN 0; END IF;
        IF action = 'claim' THEN
            PERFORM 1 FROM fulfillment.captain_vehicles v
            WHERE v.captain_person_id = actor FOR SHARE;
            IF EXISTS (
                SELECT 1 FROM fulfillment.vehicle_safety_holds h
                WHERE h.captain_person_id = actor AND h.released_at IS NULL
            ) THEN RETURN 0; END IF;
        END IF;
    ELSE
        RETURN -1;
    END IF;

    IF ord.revision <> expected THEN
        IF ord.revision - 1 = expected AND EXISTS (
            SELECT FROM fulfillment.events e WHERE e.order_id = target_order AND e.revision = ord.revision
            AND e.actor_id = actor AND e.action = $4
        ) THEN
            IF action = 'claim' AND gate_active AND NOT EXISTS (
                SELECT FROM fulfillment.vehicle_assignment_reservations r
                WHERE r.kind = 'store' AND r.task_id = target_order
                  AND r.claim_revision = ord.revision AND r.captain_person_id = actor
                  AND (r.vehicle_id, r.selection_revision, r.identity_revision)
                      IS NOT DISTINCT FROM (p_vehicle_id, p_selection_revision, p_identity_revision)
            ) THEN RETURN -1; END IF;
            RETURN ord.revision;
        END IF;
        RETURN -1;
    END IF;

    IF ord.status <> 'ready' THEN RETURN -1; END IF;

    IF action = 'request' AND (task.order_id IS NULL OR task.stage = 'withdrawn' OR
       (task.stage = 'offered' AND task.offer_expires_at <= clock_timestamp())) THEN
        IF ord.handover_method IS DISTINCT FROM 'delivery' THEN RETURN -1; END IF;
        IF NOT EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text)
           AND NOT finance.platform_cash_selected(target_order) THEN RETURN -1; END IF;
        IF NOT EXISTS (SELECT FROM fulfillment.captains c
               LEFT JOIN fulfillment.memberships ms ON ms.person_id = c.person_id
                   AND ms.store_id = ord.store_id AND ms.active
               WHERE c.active AND c.person_id NOT IN (actor, owner_person)
                 AND c.available_until > clock_timestamp()
                 AND (ord.delivery_source = 'bthwani' OR ms.person_id IS NOT NULL)
                 AND NOT EXISTS (
                     SELECT 1 FROM fulfillment.vehicle_safety_holds h
                     WHERE h.captain_person_id = c.person_id AND h.released_at IS NULL
                 )
                 AND (NOT gate_active OR EXISTS (SELECT FROM fulfillment.eligible_store_vehicle(c.person_id))))
        THEN RETURN -1; END IF;
        INSERT INTO fulfillment.deliveries(order_id, stage, target_captain_id, offer_expires_at,
            target_vehicle_id, target_selection_revision, target_identity_revision)
        VALUES (target_order, 'offered', NULL, clock_timestamp() + offer_window, NULL, NULL, NULL)
        ON CONFLICT (order_id) DO UPDATE
        SET stage = 'offered', target_captain_id = NULL, offer_expires_at = excluded.offer_expires_at,
            target_vehicle_id = NULL, target_selection_revision = NULL, target_identity_revision = NULL;
    ELSIF action = 'withdraw' AND task.stage = 'offered' THEN
        UPDATE fulfillment.deliveries
        SET stage = 'withdrawn', target_captain_id = NULL, offer_expires_at = NULL,
            target_vehicle_id = NULL, target_selection_revision = NULL, target_identity_revision = NULL
        WHERE order_id = target_order;
    ELSIF action = 'claim' AND task.stage = 'offered' THEN
        IF ord.handover_method IS DISTINCT FROM 'delivery' OR task.offer_expires_at <= clock_timestamp() THEN RETURN -1; END IF;
        IF task.target_captain_id IS NOT NULL AND task.target_captain_id <> actor THEN RETURN 0; END IF;
        IF ord.delivery_source = 'bthwani' AND EXISTS (
            SELECT FROM finance.order_commission_terms t
            JOIN finance.store_agreement_versions v ON v.id = t.agreement_version_id
            WHERE t.order_id = target_order AND v.scope = 'synthetic_preview'
        ) AND NOT EXISTS (
            SELECT FROM finance.synthetic_captain_pay_policies p WHERE p.currency = ord.currency
        ) THEN RETURN -2; END IF;
        PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.captain_assignment:' || actor::text, 0));
        IF EXISTS (SELECT FROM fulfillment.deliveries d WHERE d.captain_id = actor
            AND d.stage IN ('assigned', 'authorized', 'picked_up') AND d.order_id <> target_order) THEN
            RETURN -1;
        END IF;
        res_id := NULL;
        IF gate_active THEN
            IF p_vehicle_id IS NULL OR p_selection_revision IS NULL OR p_identity_revision IS NULL THEN
                RAISE EXCEPTION 'vehicle binding required after activation' USING ERRCODE = '40001';
            END IF;
            IF task.target_captain_id IS NOT NULL AND (
                task.target_vehicle_id IS DISTINCT FROM p_vehicle_id
                OR task.target_selection_revision IS DISTINCT FROM p_selection_revision
                OR task.target_identity_revision IS DISTINCT FROM p_identity_revision
            ) THEN
                RAISE EXCEPTION 'targeted offer vehicle binding changed' USING ERRCODE = '40001';
            END IF;
            receipt := fulfillment.reserve_vehicle_assignment(
                'store', target_order, ord.revision + 1, actor,
                p_vehicle_id, p_selection_revision, p_identity_revision, NULL
            );
            res_id := (receipt ->> 'reservationId')::bigint;
        END IF;
        IF finance.platform_cash_selected(target_order) AND
           NOT finance.reserve_platform_cod(target_order, actor, ord.revision + 1) THEN
            IF res_id IS NOT NULL THEN
                RAISE EXCEPTION 'cod reservation failed' USING ERRCODE = '40001';
            END IF;
            RETURN -1;
        END IF;
        UPDATE fulfillment.deliveries
        SET stage = 'assigned', captain_id = actor, target_captain_id = NULL, offer_expires_at = NULL,
            target_vehicle_id = NULL, target_selection_revision = NULL, target_identity_revision = NULL,
            reservation_id = res_id
        WHERE order_id = target_order AND offer_expires_at > clock_timestamp();
        IF NOT FOUND THEN
            PERFORM finance.release_platform_cod(target_order);
            IF res_id IS NOT NULL THEN
                RAISE EXCEPTION 'offer expired' USING ERRCODE = '40001';
            END IF;
            RETURN -1;
        END IF;
    ELSIF action = 'decline' AND (task.stage = 'assigned' OR (task.stage = 'offered' AND task.target_captain_id IS NOT NULL AND task.target_captain_id = actor)) THEN
        PERFORM finance.release_platform_cod(target_order);
        IF task.stage = 'assigned' THEN
            PERFORM fulfillment.finish_vehicle_assignment('store', target_order, task.reservation_id, 'declined');
        END IF;
        UPDATE fulfillment.deliveries
        SET stage = 'withdrawn', captain_id = NULL, target_captain_id = NULL, offer_expires_at = NULL,
            target_vehicle_id = NULL, target_selection_revision = NULL, target_identity_revision = NULL,
            reservation_id = NULL
        WHERE order_id = target_order;
    ELSIF action = 'reoffer' AND task.stage IN ('assigned', 'authorized') THEN
        PERFORM finance.release_platform_cod(target_order);
        PERFORM fulfillment.finish_vehicle_assignment('store', target_order, task.reservation_id, 'reoffered');
        IF ord.handover_method = 'delivery' THEN
            UPDATE fulfillment.deliveries
            SET stage = 'offered', captain_id = NULL, target_captain_id = NULL,
                target_vehicle_id = NULL, target_selection_revision = NULL, target_identity_revision = NULL,
                reservation_id = NULL, offer_expires_at = clock_timestamp() + offer_window
            WHERE order_id = target_order;
        ELSE
            UPDATE fulfillment.deliveries
            SET stage = 'withdrawn', captain_id = NULL, target_captain_id = NULL,
                target_vehicle_id = NULL, target_selection_revision = NULL, target_identity_revision = NULL,
                reservation_id = NULL, offer_expires_at = NULL
            WHERE order_id = target_order;
        END IF;
    ELSIF action = 'authorize' AND task.stage = 'assigned' THEN
        PERFORM 1 FROM fulfillment.captains c
        WHERE c.person_id = task.captain_id AND c.active
          AND (ord.delivery_source = 'bthwani' OR EXISTS (
              SELECT FROM fulfillment.memberships ms
              WHERE ms.person_id = c.person_id AND ms.store_id = ord.store_id AND ms.active
              FOR SHARE OF ms))
        FOR SHARE OF c;
        IF NOT FOUND THEN RETURN -1; END IF;
        PERFORM 1 FROM fulfillment.captain_vehicles v
        WHERE v.captain_person_id = task.captain_id FOR SHARE;
        IF EXISTS (
            SELECT 1 FROM fulfillment.vehicle_safety_holds h
            WHERE h.captain_person_id = task.captain_id AND h.released_at IS NULL
        ) THEN RETURN -1; END IF;
        IF task.reservation_id IS NOT NULL AND EXISTS (
            SELECT 1 FROM fulfillment.vehicle_assignment_reservations vr
            JOIN fulfillment.registered_vehicle_holds h ON h.vehicle_id = vr.vehicle_id AND h.released_at IS NULL
            WHERE vr.id = task.reservation_id
        ) THEN RETURN -1; END IF;
        UPDATE fulfillment.deliveries SET stage = 'authorized' WHERE order_id = target_order;
    ELSIF action = 'pickup' AND task.stage = 'authorized' THEN
        UPDATE fulfillment.deliveries SET stage = 'picked_up' WHERE order_id = target_order;
    ELSIF action = 'receive' AND task.stage = 'picked_up' THEN
        PERFORM fulfillment.finish_vehicle_assignment('store', target_order, task.reservation_id, 'delivered');
        UPDATE fulfillment.deliveries SET stage = 'delivered' WHERE order_id = target_order;
    ELSE
        RETURN -1;
    END IF;
    next_revision := commerce.advance_delivery(target_order, action = 'receive');
    INSERT INTO fulfillment.events(order_id, revision, actor_id, action)
    VALUES (target_order, next_revision, actor, action);
    RETURN next_revision;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.transition_with_vehicle(subject uuid, target_order bigint, expected bigint, action text, target_store bigint, p_vehicle_id bigint, p_selection_revision bigint, p_identity_revision bigint) FROM PUBLIC;
