-- +goose Up
SET LOCAL check_function_bodies = off;

-- Decision #272: Peak-hour Operator multi-order assignment to one Captain.
-- Default Captain self-claim stays strictly single-order (assignment_fenced = true).
-- An active Operator may explicitly override for ready delivery orders up to 3
-- simultaneous active deliveries per Captain, preserving independent custody,
-- vehicle reservation, COD reservation, handoff code, and earnings per order.

ALTER TABLE fulfillment.deliveries
    ADD COLUMN peak_override boolean NOT NULL DEFAULT false,
    ADD COLUMN peak_assigned_by bigint REFERENCES identity.people(id),
    ADD COLUMN peak_reason text;

ALTER TABLE fulfillment.deliveries
    ADD CONSTRAINT deliveries_peak_override_consistency CHECK (
        (NOT peak_override AND assignment_fenced AND peak_assigned_by IS NULL AND peak_reason IS NULL)
        OR (
            peak_override
            AND NOT assignment_fenced
            AND peak_assigned_by IS NOT NULL
            AND peak_reason IS NOT NULL
            AND char_length(peak_reason) BETWEEN 3 AND 300
            AND peak_reason = btrim(peak_reason)
            AND peak_reason !~ '[[:cntrl:]]'
        )
    ),
    ADD CONSTRAINT deliveries_peak_override_stage CHECK (
        NOT peak_override OR stage IN ('assigned', 'authorized', 'picked_up', 'delivered')
    );

ALTER TABLE fulfillment.vehicle_assignment_reservations
    ADD COLUMN peak_override boolean NOT NULL DEFAULT false;

ALTER TABLE fulfillment.vehicle_assignment_reservations
    ADD CONSTRAINT vehicle_assignment_reservations_peak_store_only CHECK (
        NOT peak_override OR kind = 'store'
    );

DROP INDEX fulfillment.vehicle_assignment_active_captain_idx;
CREATE UNIQUE INDEX vehicle_assignment_active_captain_idx
    ON fulfillment.vehicle_assignment_reservations (captain_person_id)
    WHERE (released_at IS NULL AND NOT peak_override);

DROP INDEX fulfillment.vehicle_assignment_active_vehicle_idx;
CREATE UNIQUE INDEX vehicle_assignment_active_vehicle_idx
    ON fulfillment.vehicle_assignment_reservations (vehicle_id)
    WHERE (released_at IS NULL AND NOT peak_override);

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.guard_captain_assignment() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    active_count integer;
BEGIN
    IF NEW.assignment_fenced IS DISTINCT FROM (NOT NEW.peak_override) THEN
        RAISE EXCEPTION 'assignment fence mismatch' USING ERRCODE = '23514';
    END IF;
    IF TG_OP = 'UPDATE'
       AND OLD.stage IN ('assigned', 'authorized', 'picked_up')
       AND NEW.stage IN ('assigned', 'authorized', 'picked_up') THEN
        IF NEW.assignment_fenced IS DISTINCT FROM OLD.assignment_fenced
           OR NEW.peak_override IS DISTINCT FROM OLD.peak_override
           OR NEW.peak_assigned_by IS DISTINCT FROM OLD.peak_assigned_by
           OR NEW.peak_reason IS DISTINCT FROM OLD.peak_reason
           OR NEW.captain_id IS DISTINCT FROM OLD.captain_id THEN
            RAISE EXCEPTION 'active assignment fence cannot be changed' USING ERRCODE = '23514';
        END IF;
        RETURN NEW;
    END IF;
    IF NEW.stage NOT IN ('assigned', 'authorized', 'picked_up') THEN
        RETURN NEW;
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.captain_assignment:' || NEW.captain_id::text, 0));
    IF NOT NEW.peak_override THEN
        IF EXISTS (
            SELECT FROM fulfillment.deliveries d
            WHERE d.captain_id = NEW.captain_id
              AND d.stage IN ('assigned', 'authorized', 'picked_up')
              AND d.order_id <> NEW.order_id
        ) THEN
            RAISE EXCEPTION 'Captain has an active assignment' USING ERRCODE = '23505';
        END IF;
    ELSE
        SELECT count(*)::integer INTO active_count
        FROM fulfillment.deliveries d
        WHERE d.captain_id = NEW.captain_id
          AND d.stage IN ('assigned', 'authorized', 'picked_up')
          AND d.order_id <> NEW.order_id;
        IF active_count >= 3 THEN
            RAISE EXCEPTION 'Captain peak active delivery limit reached' USING ERRCODE = '23514';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.guard_captain_assignment() FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.transition_with_vehicle(subject uuid, target_order bigint, expected bigint, action text, target_store bigint, p_vehicle_id bigint, p_selection_revision bigint, p_identity_revision bigint) RETURNS bigint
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
            IF NOT gate_active AND EXISTS (
                SELECT 1 FROM fulfillment.vehicle_registry_selections sel
                JOIN fulfillment.registered_vehicle_holds h ON h.vehicle_id = sel.vehicle_id AND h.released_at IS NULL
                WHERE sel.captain_person_id = actor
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
                     SELECT 1 FROM fulfillment.vehicle_registry_selections sel
                     JOIN fulfillment.registered_vehicle_holds h ON h.vehicle_id = sel.vehicle_id AND h.released_at IS NULL
                     WHERE sel.captain_person_id = c.person_id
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
            reservation_id = NULL, assignment_fenced = true, peak_override = false,
            peak_assigned_by = NULL, peak_reason = NULL
        WHERE order_id = target_order;
    ELSIF action = 'reoffer' AND task.stage IN ('assigned', 'authorized') THEN
        PERFORM finance.release_platform_cod(target_order);
        PERFORM fulfillment.finish_vehicle_assignment('store', target_order, task.reservation_id, 'reoffered');
        IF ord.handover_method = 'delivery' THEN
            UPDATE fulfillment.deliveries
            SET stage = 'offered', captain_id = NULL, target_captain_id = NULL,
                target_vehicle_id = NULL, target_selection_revision = NULL, target_identity_revision = NULL,
                reservation_id = NULL, offer_expires_at = clock_timestamp() + offer_window,
                assignment_fenced = true, peak_override = false,
                peak_assigned_by = NULL, peak_reason = NULL
            WHERE order_id = target_order;
        ELSE
            UPDATE fulfillment.deliveries
            SET stage = 'withdrawn', captain_id = NULL, target_captain_id = NULL,
                target_vehicle_id = NULL, target_selection_revision = NULL, target_identity_revision = NULL,
                reservation_id = NULL, offer_expires_at = NULL,
                assignment_fenced = true, peak_override = false,
                peak_assigned_by = NULL, peak_reason = NULL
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

-- +goose StatementBegin
CREATE FUNCTION fulfillment.reserve_peak_store_vehicle(p_task_id bigint, p_claim_revision bigint, p_captain bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    existing fulfillment.vehicle_assignment_reservations;
    sel fulfillment.vehicle_registry_selections;
    v fulfillment.registered_vehicles;
    pol_ver bigint;
    created fulfillment.vehicle_assignment_reservations;
BEGIN
    IF p_task_id IS NULL OR p_task_id < 1 OR p_claim_revision IS NULL OR p_claim_revision < 1 OR p_captain IS NULL OR p_captain < 1 THEN
        RAISE EXCEPTION 'invalid vehicle assignment binding' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO existing FROM fulfillment.vehicle_assignment_reservations
    WHERE kind = 'store' AND task_id = p_task_id AND claim_revision = p_claim_revision;
    IF FOUND THEN
        IF existing.captain_person_id IS DISTINCT FROM p_captain THEN
            RAISE EXCEPTION 'conflicting reservation binding' USING ERRCODE = '40001';
        END IF;
        RETURN jsonb_build_object(
            'reservationId', existing.id,
            'vehicleId', existing.vehicle_id,
            'selectionRevision', existing.selection_revision,
            'identityRevision', existing.identity_revision,
            'policyVersion', existing.policy_version
        );
    END IF;

    PERFORM pg_advisory_xact_lock_shared(81312, 1);

    SELECT * INTO sel FROM fulfillment.vehicle_registry_selections
    WHERE captain_person_id = p_captain;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'vehicle selection required' USING ERRCODE = '40001';
    END IF;

    SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id = sel.vehicle_id;
    IF NOT FOUND OR v.captain_person_id <> p_captain OR v.verification_state <> 'verified' THEN
        RAISE EXCEPTION 'vehicle not eligible' USING ERRCODE = '40001';
    END IF;

    IF EXISTS (
        SELECT 1 FROM fulfillment.registered_vehicle_holds h
        WHERE h.vehicle_id = v.id AND h.released_at IS NULL
    ) THEN
        RAISE EXCEPTION 'vehicle is under safety hold' USING ERRCODE = '40001';
    END IF;

    IF EXISTS (
        SELECT 1 FROM fulfillment.vehicle_assignment_reservations r
        WHERE r.captain_person_id = p_captain
          AND r.released_at IS NULL
          AND (r.kind <> 'store' OR r.vehicle_id <> v.id)
    ) THEN
        RAISE EXCEPTION 'captain has incompatible active reservation' USING ERRCODE = '40001';
    END IF;

    pol_ver := fulfillment.check_vehicle_assignment_policy('store', v, NULL);

    INSERT INTO fulfillment.vehicle_assignment_reservations(
        kind, task_id, claim_revision, captain_person_id, vehicle_id,
        selection_revision, identity_revision, policy_version, peak_override
    ) VALUES (
        'store', p_task_id, p_claim_revision, p_captain, v.id,
        sel.revision, v.identity_revision, pol_ver, true
    ) RETURNING * INTO created;

    RETURN jsonb_build_object(
        'reservationId', created.id,
        'vehicleId', created.vehicle_id,
        'selectionRevision', created.selection_revision,
        'identityRevision', created.identity_revision,
        'policyVersion', created.policy_version
    );
EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'vehicle assignment already reserved' USING ERRCODE = '40001';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.reserve_peak_store_vehicle(p_task_id bigint, p_claim_revision bigint, p_captain bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_operator_peak_dispatch_candidates(subject uuid, target_order bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    ord commerce.orders%ROWTYPE;
    task fulfillment.deliveries%ROWTYPE;
    owner_person bigint;
    gate_active boolean;
    stage_text text;
    items jsonb;
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF target_order IS NULL OR target_order < 1 THEN RETURN '400'::jsonb; END IF;

    SELECT * INTO ord FROM commerce.orders WHERE id = target_order;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    SELECT * INTO task FROM fulfillment.deliveries WHERE order_id = target_order;
    IF task.order_id IS NULL THEN
        stage_text := NULL;
    ELSIF task.stage = 'offered' AND task.offer_expires_at <= statement_timestamp() THEN
        stage_text := 'expired';
    ELSE
        stage_text := task.stage;
    END IF;

    SELECT m.person_id INTO owner_person
    FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id = so.merchant_id
    WHERE so.store_id = ord.store_id AND m.state = 'active';

    SELECT active INTO gate_active FROM fulfillment.vehicle_assignment_activation WHERE id = 1;

    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'captainId', q.person_id,
        'activeDeliveries', q.active_deliveries,
        'peakCap', 3,
        'availableSeconds', q.available_seconds
    ) ORDER BY q.active_deliveries ASC, q.person_id ASC), '[]'::jsonb)
    INTO items
    FROM (
        SELECT
            c.person_id,
            (SELECT count(*)::integer FROM fulfillment.deliveries d
             WHERE d.captain_id = c.person_id
               AND d.stage IN ('assigned', 'authorized', 'picked_up')) AS active_deliveries,
            GREATEST(0, ceil(EXTRACT(epoch FROM (c.available_until - statement_timestamp()))))::integer AS available_seconds
        FROM fulfillment.captains c
        WHERE c.active
          AND c.available_until > statement_timestamp()
          AND c.person_id <> ord.customer_person_id
          AND (owner_person IS NULL OR c.person_id <> owner_person)
          AND (ord.delivery_source = 'bthwani' OR EXISTS (
              SELECT 1 FROM fulfillment.memberships ms
              WHERE ms.person_id = c.person_id AND ms.store_id = ord.store_id AND ms.active
          ))
          AND NOT EXISTS (
              SELECT 1 FROM fulfillment.vehicle_registry_selections sel
              JOIN fulfillment.registered_vehicle_holds h ON h.vehicle_id = sel.vehicle_id AND h.released_at IS NULL
              WHERE sel.captain_person_id = c.person_id
          )
          AND NOT EXISTS (
              SELECT 1 FROM fulfillment.vehicle_assignment_reservations r
              WHERE r.captain_person_id = c.person_id
                AND r.released_at IS NULL
                AND r.kind <> 'store'
          )
          AND (NOT gate_active OR EXISTS (SELECT FROM fulfillment.eligible_store_vehicle(c.person_id)))
    ) q
    WHERE q.active_deliveries < 3;

    RETURN jsonb_build_object(
        'orderId', ord.id,
        'revision', ord.revision::text,
        'deliverySource', ord.delivery_source,
        'deliveryStage', stage_text,
        'maxPeakActive', 3,
        'candidates', items
    );
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.list_operator_peak_dispatch_candidates(subject uuid, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_operator_peak_dispatch_candidates(subject uuid, target_order bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.operator_assign_peak_delivery(subject uuid, target_order bigint, expected bigint, target_captain bigint, reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    ord commerce.orders%ROWTYPE;
    task fulfillment.deliveries%ROWTYPE;
    owner_person bigint;
    gate_active boolean;
    norm_reason text := btrim(coalesce(reason, ''));
    active_count integer;
    receipt jsonb;
    res_id bigint;
    next_revision bigint;
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF target_order IS NULL OR target_order < 1 OR expected IS NULL OR expected < 1
       OR target_captain IS NULL OR target_captain < 1
       OR char_length(norm_reason) NOT BETWEEN 3 AND 300
       OR norm_reason ~ '[[:cntrl:]]' THEN
        RETURN '400'::jsonb;
    END IF;

    PERFORM 1 FROM identity.people WHERE id = actor FOR KEY SHARE;

    SELECT * INTO ord FROM commerce.orders WHERE id = target_order FOR UPDATE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    SELECT * INTO task FROM fulfillment.deliveries WHERE order_id = target_order;

    IF ord.revision <> expected THEN
        IF ord.revision - 1 = expected
           AND task.captain_id = target_captain
           AND task.peak_override
           AND EXISTS (
               SELECT 1 FROM fulfillment.events e
               WHERE e.order_id = target_order
                 AND e.revision = ord.revision
                 AND e.actor_id = actor
                 AND e.action = 'operator_assign_peak'
           ) THEN
            SELECT count(*)::integer INTO active_count
            FROM fulfillment.deliveries d
            WHERE d.captain_id = target_captain
              AND d.stage IN ('assigned', 'authorized', 'picked_up');
            RETURN jsonb_build_object(
                'orderId', target_order,
                'revision', ord.revision::text,
                'captainId', target_captain,
                'stage', task.stage,
                'peakOverride', true,
                'activeDeliveries', active_count
            );
        END IF;
        RETURN '409'::jsonb;
    END IF;

    IF ord.status <> 'ready' OR ord.handover_method IS DISTINCT FROM 'delivery' THEN
        RETURN '409'::jsonb;
    END IF;

    IF task.order_id IS NOT NULL AND task.stage NOT IN ('withdrawn', 'offered') THEN
        RETURN '409'::jsonb;
    END IF;

    IF NOT EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text)
       AND NOT finance.platform_cash_selected(target_order) THEN
        RETURN '409'::jsonb;
    END IF;

    SELECT m.person_id INTO owner_person
    FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id = so.merchant_id
    WHERE so.store_id = ord.store_id AND m.state = 'active'
    FOR SHARE OF so, m;
    IF NOT FOUND THEN RETURN '409'::jsonb; END IF;

    IF target_captain = ord.customer_person_id OR target_captain = owner_person THEN
        RETURN '409'::jsonb;
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.captain_assignment:' || target_captain::text, 0));

    PERFORM 1 FROM fulfillment.captains c
    WHERE c.person_id = target_captain
      AND c.active
      AND c.available_until > clock_timestamp()
      AND (ord.delivery_source = 'bthwani' OR EXISTS (
          SELECT 1 FROM fulfillment.memberships ms
          WHERE ms.person_id = c.person_id AND ms.store_id = ord.store_id AND ms.active
          FOR SHARE OF ms
      ))
    FOR SHARE OF c;
    IF NOT FOUND THEN RETURN '409'::jsonb; END IF;

    IF EXISTS (
        SELECT 1 FROM fulfillment.vehicle_registry_selections sel
        JOIN fulfillment.registered_vehicle_holds h ON h.vehicle_id = sel.vehicle_id AND h.released_at IS NULL
        WHERE sel.captain_person_id = target_captain
    ) THEN
        RETURN '409'::jsonb;
    END IF;

    IF EXISTS (
        SELECT 1 FROM fulfillment.vehicle_assignment_reservations r
        WHERE r.captain_person_id = target_captain
          AND r.released_at IS NULL
          AND r.kind <> 'store'
    ) THEN
        RETURN '409'::jsonb;
    END IF;

    SELECT count(*)::integer INTO active_count
    FROM fulfillment.deliveries d
    WHERE d.captain_id = target_captain
      AND d.stage IN ('assigned', 'authorized', 'picked_up')
      AND d.order_id <> target_order;
    IF active_count >= 3 THEN
        RETURN '409'::jsonb;
    END IF;

    IF ord.delivery_source = 'bthwani' AND EXISTS (
        SELECT 1 FROM finance.order_commission_terms t
        JOIN finance.store_agreement_versions v ON v.id = t.agreement_version_id
        WHERE t.order_id = target_order AND v.scope = 'synthetic_preview'
    ) AND NOT EXISTS (
        SELECT 1 FROM finance.synthetic_captain_pay_policies p WHERE p.currency = ord.currency
    ) THEN
        RETURN '422'::jsonb;
    END IF;

    SELECT active INTO gate_active FROM fulfillment.vehicle_assignment_activation WHERE id = 1 FOR SHARE;
    res_id := NULL;

    BEGIN
        IF gate_active THEN
            receipt := fulfillment.reserve_peak_store_vehicle(target_order, ord.revision + 1, target_captain);
            res_id := (receipt ->> 'reservationId')::bigint;
        END IF;

        IF finance.platform_cash_selected(target_order)
           AND NOT finance.reserve_platform_cod(target_order, target_captain, ord.revision + 1) THEN
            RAISE EXCEPTION 'cod reservation failed' USING ERRCODE = '40001';
        END IF;

        INSERT INTO fulfillment.deliveries(
            order_id, stage, captain_id, target_captain_id, offer_expires_at,
            target_vehicle_id, target_selection_revision, target_identity_revision,
            reservation_id, assignment_fenced, peak_override, peak_assigned_by, peak_reason
        ) VALUES (
            target_order, 'assigned', target_captain, NULL, NULL,
            NULL, NULL, NULL,
            res_id, false, true, actor, norm_reason
        )
        ON CONFLICT (order_id) DO UPDATE SET
            stage = 'assigned',
            captain_id = target_captain,
            target_captain_id = NULL,
            offer_expires_at = NULL,
            target_vehicle_id = NULL,
            target_selection_revision = NULL,
            target_identity_revision = NULL,
            reservation_id = res_id,
            assignment_fenced = false,
            peak_override = true,
            peak_assigned_by = actor,
            peak_reason = norm_reason;

        next_revision := commerce.advance_delivery(target_order, false);
        INSERT INTO fulfillment.events(order_id, revision, actor_id, action)
        VALUES (target_order, next_revision, actor, 'operator_assign_peak');
    EXCEPTION WHEN SQLSTATE '40001' THEN
        RETURN '409'::jsonb;
    END;

    RETURN jsonb_build_object(
        'orderId', target_order,
        'revision', next_revision::text,
        'captainId', target_captain,
        'stage', 'assigned',
        'peakOverride', true,
        'activeDeliveries', active_count + 1
    );
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.operator_assign_peak_delivery(subject uuid, target_order bigint, expected bigint, target_captain bigint, reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.operator_assign_peak_delivery(subject uuid, target_order bigint, expected bigint, target_captain bigint, reason text) TO scope_runtime;
