-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.act(subject uuid, target_order bigint, expected bigint, action text, proof text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    task fulfillment.deliveries%ROWTYPE;
BEGIN
    -- Checkout locks the Person before the order. Match that order before
    -- checking receipt proof, even when the transition has not run yet.
    PERFORM 1 FROM identity.people p
    JOIN identity.identity_links l ON l.person_id = p.id
    WHERE l.provider_subject = subject FOR KEY SHARE OF p;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF action = 'receive' THEN
        PERFORM 1 FROM commerce.orders o JOIN identity.identity_links l ON l.person_id=o.customer_person_id
        WHERE o.id=target_order AND l.provider_subject=subject FOR UPDATE OF o FOR SHARE OF l;
        IF NOT FOUND THEN RETURN 0; END IF;
        SELECT * INTO task FROM fulfillment.deliveries WHERE order_id=target_order;
        -- A retry after commit is handled by the existing actor/revision event.
        IF task.stage = 'picked_up' THEN
            IF task.retry_after > clock_timestamp() THEN RETURN -1; END IF;
            IF task.handoff_code IS DISTINCT FROM proof THEN
                UPDATE fulfillment.deliveries SET retry_after=clock_timestamp()+interval '3 seconds'
                WHERE order_id=target_order;
                RETURN -1;
            END IF;
        END IF;
    END IF;
    RETURN fulfillment.transition(subject,target_order,expected,action,NULL);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.act(subject uuid, target_order bigint, expected bigint, action text, proof text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.act(subject uuid, target_order bigint, expected bigint, action text, proof text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_store_bthwani_candidates(subject uuid, target_store bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    owner_person bigint;
    gate_active boolean;
    candidate record;
    eligible record;
    items jsonb := '[]'::jsonb;
    selected_type text;
BEGIN
    SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject = subject;
    IF actor IS NULL OR target_store IS NULL THEN RETURN NULL; END IF;
    SELECT m.person_id INTO owner_person FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id = so.merchant_id WHERE so.store_id = target_store AND m.state = 'active';
    IF owner_person IS DISTINCT FROM actor OR NOT EXISTS (
        SELECT FROM identity.store_access_grants WHERE store_id = target_store AND person_id = actor AND revoked_at IS NULL
    ) THEN RETURN NULL; END IF;
    SELECT active INTO gate_active FROM fulfillment.vehicle_assignment_activation WHERE id = 1 FOR SHARE;
    FOR candidate IN
        SELECT c.person_id, c.available_until, v.vehicle_type
        FROM fulfillment.captains c LEFT JOIN fulfillment.captain_vehicles v ON v.captain_person_id = c.person_id
        WHERE c.active AND c.person_id <> owner_person AND c.available_until > clock_timestamp()
          AND NOT EXISTS (SELECT FROM fulfillment.vehicle_safety_holds h
              WHERE h.captain_person_id = c.person_id AND h.released_at IS NULL)
        ORDER BY c.available_until DESC, c.person_id
    LOOP
        selected_type := candidate.vehicle_type;
        IF gate_active THEN
            SELECT * INTO eligible FROM fulfillment.eligible_store_vehicle(candidate.person_id);
            IF NOT FOUND THEN CONTINUE; END IF;
            selected_type := eligible.vehicle_type;
        END IF;
        items := items || jsonb_build_array(jsonb_build_object(
            'captainPersonId', candidate.person_id, 'vehicleType', selected_type, 'availableUntil', candidate.available_until
        ));
    END LOOP;
    RETURN items;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.list_store_bthwani_candidates(subject uuid, target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_store_bthwani_candidates(subject uuid, target_store bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.offer_to_bthwani_captain(subject uuid, target_store bigint, target_order bigint, expected bigint, selected_captain bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    owner_person bigint;
    ord commerce.orders%ROWTYPE;
    task fulfillment.deliveries%ROWTYPE;
    next_revision bigint;
    gate_active boolean;
    eligible record;
    t_vid bigint := NULL;
    t_srev bigint := NULL;
    t_irev bigint := NULL;
    offer_window constant interval := interval '5 minutes';
BEGIN
    IF expected IS NULL OR expected < 1 OR selected_captain IS NULL OR selected_captain < 1 THEN
        RETURN -1;
    END IF;
    SELECT active INTO gate_active FROM fulfillment.vehicle_assignment_activation WHERE id = 1 FOR SHARE;
    SELECT person_id INTO actor FROM identity.identity_links
    WHERE provider_subject = subject FOR SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    -- Event actor foreign keys need a Person key-share lock. Take it
    -- before the order, as checkout already locks the Person first.
    PERFORM 1 FROM identity.people WHERE id = actor FOR KEY SHARE;

    SELECT * INTO ord FROM commerce.orders WHERE id = target_order FOR UPDATE;
    IF NOT FOUND THEN RETURN 0; END IF;
    SELECT m.person_id INTO owner_person FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id = so.merchant_id
    WHERE so.store_id = ord.store_id AND m.state = 'active' FOR SHARE OF so, m;
    IF target_store IS DISTINCT FROM ord.store_id OR actor IS DISTINCT FROM owner_person THEN
        RETURN 0;
    END IF;
    PERFORM 1 FROM identity.store_access_grants
    WHERE store_id = target_store AND person_id = actor AND revoked_at IS NULL FOR SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF ord.revision <> expected THEN
        IF ord.revision - 1 = expected AND EXISTS (
            SELECT 1 FROM fulfillment.events e
            WHERE e.order_id = target_order AND e.revision = ord.revision
              AND e.actor_id = actor AND e.action = 'target_offer'
              AND EXISTS (
                  SELECT 1 FROM fulfillment.deliveries d
                  WHERE d.order_id = target_order AND d.stage = 'offered'
                    AND d.target_captain_id = selected_captain
              )
        ) THEN RETURN ord.revision; END IF;
        RETURN -1;
    END IF;

    IF ord.status <> 'ready' OR ord.handover_method IS DISTINCT FROM 'delivery'
       OR ord.delivery_source IS DISTINCT FROM 'bthwani' THEN
        RETURN -1;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text)
       AND NOT finance.platform_cash_selected(target_order) THEN
        RETURN -1;
    END IF;

    SELECT * INTO task FROM fulfillment.deliveries WHERE order_id = target_order;
    IF NOT (task.order_id IS NULL OR task.stage = 'withdrawn' OR
            (task.stage = 'offered' AND task.captain_id IS NULL AND task.reservation_id IS NULL)) THEN
        RETURN -1;
    END IF;

    IF selected_captain IN (ord.customer_person_id, owner_person) THEN
        RETURN -1;
    END IF;
    PERFORM 1 FROM fulfillment.captains c
    WHERE c.person_id = selected_captain AND c.active AND c.available_until > clock_timestamp()
    FOR SHARE OF c;
    IF NOT FOUND THEN RETURN -1; END IF;
    PERFORM 1 FROM fulfillment.captain_vehicles cv
    WHERE cv.captain_person_id = selected_captain FOR SHARE;
    IF EXISTS (
        SELECT 1 FROM fulfillment.vehicle_safety_holds h
        WHERE h.captain_person_id = selected_captain AND h.released_at IS NULL
    ) THEN RETURN -1; END IF;

    IF gate_active THEN
        SELECT * INTO eligible FROM fulfillment.eligible_store_vehicle(selected_captain);
        IF NOT FOUND THEN RETURN -1; END IF;
        t_vid := eligible.vehicle_id;
        t_srev := eligible.selection_revision;
        t_irev := eligible.identity_revision;
    END IF;

    INSERT INTO fulfillment.deliveries(
        order_id, stage, target_captain_id, offer_expires_at,
        target_vehicle_id, target_selection_revision, target_identity_revision
    ) VALUES (
        target_order, 'offered', selected_captain, clock_timestamp() + offer_window,
        t_vid, t_srev, t_irev
    ) ON CONFLICT (order_id) DO UPDATE
    SET stage = 'offered',
        captain_id = NULL,
        target_captain_id = excluded.target_captain_id,
        offer_expires_at = excluded.offer_expires_at,
        target_vehicle_id = excluded.target_vehicle_id,
        target_selection_revision = excluded.target_selection_revision,
        target_identity_revision = excluded.target_identity_revision;

    next_revision := commerce.advance_delivery(target_order, false);
    INSERT INTO fulfillment.events(order_id, revision, actor_id, action)
    VALUES (target_order, next_revision, actor, 'target_offer');
    RETURN next_revision;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.offer_to_bthwani_captain(subject uuid, target_store bigint, target_order bigint, expected bigint, selected_captain bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.offer_to_bthwani_captain(subject uuid, target_store bigint, target_order bigint, expected bigint, selected_captain bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.reoffer_automatic(subject uuid, target_store bigint, target_order bigint, expected bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    owner_person bigint;
    ord commerce.orders%ROWTYPE;
    task fulfillment.deliveries%ROWTYPE;
    next_revision bigint;
    gate_active boolean;
    offer_window constant interval := interval '5 minutes';
BEGIN
    IF expected IS NULL OR expected < 1 THEN RETURN -1; END IF;
    SELECT active INTO gate_active FROM fulfillment.vehicle_assignment_activation WHERE id = 1 FOR SHARE;
    SELECT person_id INTO actor FROM identity.identity_links
    WHERE provider_subject = subject FOR SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    -- Event actor foreign keys need a Person key-share lock. Take it
    -- before the order, as checkout already locks the Person first.
    PERFORM 1 FROM identity.people WHERE id = actor FOR KEY SHARE;

    SELECT * INTO ord FROM commerce.orders WHERE id = target_order FOR UPDATE;
    IF NOT FOUND THEN RETURN 0; END IF;
    SELECT m.person_id INTO owner_person FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id = so.merchant_id
    WHERE so.store_id = ord.store_id AND m.state = 'active' FOR SHARE OF so, m;
    IF target_store IS DISTINCT FROM ord.store_id OR actor IS DISTINCT FROM owner_person THEN
        RETURN 0;
    END IF;
    PERFORM 1 FROM identity.store_access_grants
    WHERE store_id = target_store AND person_id = actor AND revoked_at IS NULL FOR SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF ord.revision <> expected THEN
        IF ord.revision - 1 = expected AND EXISTS (
            SELECT 1 FROM fulfillment.events e
            WHERE e.order_id = target_order AND e.revision = ord.revision
              AND e.actor_id = actor AND e.action = 'reoffer_auto'
        ) THEN RETURN ord.revision; END IF;
        RETURN -1;
    END IF;

    IF ord.status <> 'ready' OR ord.handover_method IS DISTINCT FROM 'delivery'
       OR ord.delivery_source IS DISTINCT FROM 'bthwani' THEN
        RETURN -1;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text)
       AND NOT finance.platform_cash_selected(target_order) THEN
        RETURN -1;
    END IF;

    SELECT * INTO task FROM fulfillment.deliveries WHERE order_id = target_order;
    IF task.stage = 'offered' AND task.target_captain_id IS NULL
       AND task.offer_expires_at > clock_timestamp() THEN RETURN ord.revision; END IF;
    IF task.order_id IS NULL OR NOT (task.stage = 'withdrawn' OR
            (task.stage = 'offered' AND task.captain_id IS NULL AND task.reservation_id IS NULL)) THEN
        RETURN -1;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM fulfillment.captains c
           WHERE c.active AND c.person_id NOT IN (ord.customer_person_id, owner_person)
             AND c.available_until > clock_timestamp()
             AND NOT EXISTS (
                 SELECT 1 FROM fulfillment.vehicle_safety_holds h
                 WHERE h.captain_person_id = c.person_id AND h.released_at IS NULL
             )
             AND (NOT gate_active OR EXISTS (SELECT FROM fulfillment.eligible_store_vehicle(c.person_id))))
    THEN RETURN -1; END IF;

    UPDATE fulfillment.deliveries
    SET stage = 'offered',
        captain_id = NULL,
        target_captain_id = NULL, target_vehicle_id = NULL,
        target_selection_revision = NULL, target_identity_revision = NULL,
        offer_expires_at = clock_timestamp() + offer_window
    WHERE order_id = target_order;

    next_revision := commerce.advance_delivery(target_order, false);
    INSERT INTO fulfillment.events(order_id, revision, actor_id, action)
    VALUES (target_order, next_revision, actor, 'reoffer_auto');
    RETURN next_revision;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.reoffer_automatic(subject uuid, target_store bigint, target_order bigint, expected bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.reoffer_automatic(subject uuid, target_store bigint, target_order bigint, expected bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.rotate_proof() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    NEW.handoff_code := CASE WHEN NEW.stage = 'picked_up' THEN left(gen_random_uuid()::text,8) END;
    NEW.retry_after := NULL;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.rotate_proof() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.set_availability(subject uuid, expected bigint, duration_minutes integer) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    captain fulfillment.captains%ROWTYPE;
BEGIN
    IF expected IS NULL OR expected < 1 OR duration_minutes IS NULL OR duration_minutes NOT BETWEEN 0 AND 1440 THEN
        RETURN -1;
    END IF;
    SELECT c.* INTO captain FROM fulfillment.captains c
    JOIN identity.identity_links l ON l.person_id = c.person_id
    WHERE c.active AND l.provider_subject = subject FOR UPDATE OF c FOR SHARE OF l;
    IF NOT FOUND THEN RETURN 0; END IF;

    -- A lost response cannot extend a window or undo a later stop.
    IF captain.availability_revision <> expected THEN
        IF captain.availability_revision - 1 = expected AND captain.last_minutes = duration_minutes THEN
            RETURN captain.availability_revision;
        END IF;
        RETURN -1;
    END IF;

    UPDATE fulfillment.captains
    SET availability_revision = expected + 1, last_minutes = duration_minutes,
        available_until = CASE WHEN duration_minutes > 0 THEN clock_timestamp() + make_interval(mins => duration_minutes) END
    WHERE person_id = captain.person_id;
    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.set_availability(subject uuid, expected bigint, duration_minutes integer) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.set_availability(subject uuid, expected bigint, duration_minutes integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.set_store_captain(subject uuid, target_store bigint, target_captain bigint, is_active boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    owner_person bigint;
    cap_active boolean;
BEGIN
    IF is_active IS NULL THEN
        RETURN -3;
    END IF;

    SELECT m.person_id INTO owner_person
    FROM identity.identity_links l
    JOIN merchants.merchants m ON m.person_id = l.person_id AND m.state = 'active'
    JOIN merchants.store_owners so ON so.merchant_id = m.id AND so.store_id = target_store
    JOIN identity.store_access_grants g ON g.store_id = so.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject = subject
    FOR SHARE OF l, m, so, g;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF target_captain = owner_person THEN
        RETURN -1;
    END IF;

    SELECT c.active INTO cap_active
    FROM fulfillment.captains c
    WHERE c.person_id = target_captain
    FOR KEY SHARE;
    IF NOT FOUND THEN RETURN -4; END IF;

    IF is_active AND NOT cap_active THEN
        RETURN -1;
    END IF;

    INSERT INTO fulfillment.memberships (person_id, store_id, active)
    VALUES (target_captain, target_store, is_active)
    ON CONFLICT (person_id, store_id) DO UPDATE
        SET active = EXCLUDED.active;
    RETURN target_captain;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.set_store_captain(subject uuid, target_store bigint, target_captain bigint, is_active boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.set_store_captain(subject uuid, target_store bigint, target_captain bigint, is_active boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.transition(subject uuid, target_order bigint, expected bigint, action text, target_store bigint) RETURNS bigint
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT fulfillment.transition_with_vehicle(subject, target_order, expected, action, target_store, NULL, NULL, NULL);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.transition(subject uuid, target_order bigint, expected bigint, action text, target_store bigint) FROM PUBLIC;
