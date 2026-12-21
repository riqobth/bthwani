-- +goose Up
CREATE TABLE fulfillment.vehicle_safety_holds (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    captain_person_id bigint NOT NULL REFERENCES fulfillment.captain_vehicles(captain_person_id),
    place_request_id uuid NOT NULL UNIQUE,
    placed_by_operator_id bigint NOT NULL REFERENCES identity.people(id),
    placed_vehicle_revision bigint NOT NULL CHECK (placed_vehicle_revision > 0),
    vehicle_type text NOT NULL CHECK (vehicle_type IN ('bicycle', 'motorcycle', 'car', 'van')),
    plate_number text NOT NULL,
    make_model text NOT NULL,
    reason text NOT NULL CHECK (char_length(reason) BETWEEN 1 AND 500 AND reason = btrim(reason) AND reason !~ '[[:cntrl:]]'),
    return_conditions text NOT NULL CHECK (char_length(return_conditions) BETWEEN 1 AND 500 AND return_conditions = btrim(return_conditions) AND return_conditions !~ '[[:cntrl:]]'),
    placed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    release_request_id uuid UNIQUE,
    released_by_operator_id bigint REFERENCES identity.people(id),
    released_vehicle_revision bigint CHECK (released_vehicle_revision IS NULL OR released_vehicle_revision > 0),
    release_note text CHECK (release_note IS NULL OR (char_length(release_note) BETWEEN 1 AND 500 AND release_note = btrim(release_note) AND release_note !~ '[[:cntrl:]]')),
    released_at timestamptz,
    CHECK (
        (released_at IS NULL) = (release_request_id IS NULL)
        AND (released_at IS NULL) = (released_by_operator_id IS NULL)
        AND (released_at IS NULL) = (released_vehicle_revision IS NULL)
        AND (released_at IS NULL) = (release_note IS NULL)
    )
);
CREATE UNIQUE INDEX vehicle_safety_holds_active_captain_idx
    ON fulfillment.vehicle_safety_holds (captain_person_id)
    WHERE released_at IS NULL;
REVOKE ALL ON TABLE fulfillment.vehicle_safety_holds FROM PUBLIC, scope_runtime;
REVOKE ALL ON SEQUENCE fulfillment.vehicle_safety_holds_id_seq FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_safety_hold_json(h fulfillment.vehicle_safety_holds) RETURNS jsonb
LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
    SELECT jsonb_build_object(
        'id', h.id,
        'captainPersonId', h.captain_person_id,
        'active', h.released_at IS NULL,
        'placeRequestId', h.place_request_id,
        'placedByOperatorId', h.placed_by_operator_id,
        'placedVehicleRevision', h.placed_vehicle_revision,
        'vehicleType', h.vehicle_type,
        'plateNumber', h.plate_number,
        'makeModel', h.make_model,
        'reason', h.reason,
        'returnConditions', h.return_conditions,
        'placedAt', h.placed_at,
        'releaseRequestId', h.release_request_id,
        'releasedByOperatorId', h.released_by_operator_id,
        'releasedVehicleRevision', h.released_vehicle_revision,
        'releaseNote', h.release_note,
        'releasedAt', h.released_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.vehicle_safety_hold_json(fulfillment.vehicle_safety_holds) FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.place_vehicle_safety_hold(
    subject uuid,
    request_key uuid,
    captain bigint,
    expected_revision bigint,
    hold_reason text,
    conditions text
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    actor bigint;
    v fulfillment.captain_vehicles%ROWTYPE;
    h fulfillment.vehicle_safety_holds%ROWTYPE;
    norm_reason text := btrim(coalesce(hold_reason, ''));
    norm_conditions text := btrim(coalesce(conditions, ''));
BEGIN
    actor := fulfillment.maintenance_operator(subject);
    IF actor IS NULL THEN RETURN NULL; END IF;
    IF request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'::uuid
       OR captain IS NULL OR captain < 1
       OR expected_revision IS NULL OR expected_revision < 1
       OR char_length(norm_reason) NOT BETWEEN 1 AND 500 OR norm_reason ~ '[[:cntrl:]]'
       OR char_length(norm_conditions) NOT BETWEEN 1 AND 500 OR norm_conditions ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid safety hold' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.safety_hold.place:' || request_key::text, 0));
    SELECT * INTO h FROM fulfillment.vehicle_safety_holds WHERE place_request_id = request_key;
    IF FOUND THEN
        IF (h.placed_by_operator_id, h.captain_person_id, h.placed_vehicle_revision, h.reason, h.return_conditions)
           IS DISTINCT FROM (actor, captain, expected_revision, norm_reason, norm_conditions) THEN
            RAISE EXCEPTION 'safety hold request conflict' USING ERRCODE = '40001';
        END IF;
        RETURN fulfillment.vehicle_safety_hold_json(h);
    END IF;
    SELECT * INTO v FROM fulfillment.captain_vehicles WHERE captain_person_id = captain FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF v.revision <> expected_revision THEN
        RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE = '40001';
    END IF;
    IF EXISTS (SELECT 1 FROM fulfillment.vehicle_safety_holds WHERE captain_person_id = captain AND released_at IS NULL) THEN
        RAISE EXCEPTION 'active safety hold exists' USING ERRCODE = '40001';
    END IF;
    INSERT INTO fulfillment.vehicle_safety_holds(
        captain_person_id, place_request_id, placed_by_operator_id, placed_vehicle_revision,
        vehicle_type, plate_number, make_model, reason, return_conditions
    ) VALUES (
        captain, request_key, actor, v.revision,
        v.vehicle_type, v.plate_number, v.make_model, norm_reason, norm_conditions
    ) RETURNING * INTO h;
    RETURN fulfillment.vehicle_safety_hold_json(h);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.place_vehicle_safety_hold(uuid, uuid, bigint, bigint, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.place_vehicle_safety_hold(uuid, uuid, bigint, bigint, text, text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.release_vehicle_safety_hold(
    subject uuid,
    request_key uuid,
    hold_id bigint,
    expected_revision bigint,
    note text
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    actor bigint;
    v fulfillment.captain_vehicles%ROWTYPE;
    h fulfillment.vehicle_safety_holds%ROWTYPE;
    norm_note text := btrim(coalesce(note, ''));
BEGIN
    actor := fulfillment.maintenance_operator(subject);
    IF actor IS NULL THEN RETURN NULL; END IF;
    IF request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'::uuid
       OR hold_id IS NULL OR hold_id < 1
       OR expected_revision IS NULL OR expected_revision < 1
       OR char_length(norm_note) NOT BETWEEN 1 AND 500 OR norm_note ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid safety hold release' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.safety_hold.release:' || request_key::text, 0));
    SELECT * INTO h FROM fulfillment.vehicle_safety_holds WHERE release_request_id = request_key;
    IF FOUND THEN
        IF (h.id, h.released_by_operator_id, h.released_vehicle_revision, h.release_note)
           IS DISTINCT FROM (hold_id, actor, expected_revision, norm_note) THEN
            RAISE EXCEPTION 'safety hold release conflict' USING ERRCODE = '40001';
        END IF;
        RETURN fulfillment.vehicle_safety_hold_json(h);
    END IF;
    SELECT * INTO h FROM fulfillment.vehicle_safety_holds WHERE id = hold_id;
    IF NOT FOUND THEN RETURN NULL; END IF;
    SELECT * INTO v FROM fulfillment.captain_vehicles WHERE captain_person_id = h.captain_person_id FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF v.revision <> expected_revision THEN
        RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE = '40001';
    END IF;
    SELECT * INTO h FROM fulfillment.vehicle_safety_holds WHERE id = hold_id FOR UPDATE;
    IF h.released_at IS NOT NULL THEN
        RAISE EXCEPTION 'safety hold already released' USING ERRCODE = '40001';
    END IF;
    UPDATE fulfillment.vehicle_safety_holds
    SET release_request_id = request_key,
        released_by_operator_id = actor,
        released_vehicle_revision = v.revision,
        release_note = norm_note,
        released_at = clock_timestamp()
    WHERE id = hold_id
    RETURNING * INTO h;
    RETURN fulfillment.vehicle_safety_hold_json(h);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.release_vehicle_safety_hold(uuid, uuid, bigint, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.release_vehicle_safety_hold(uuid, uuid, bigint, bigint, text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.captain_vehicle_safety_holds(subject uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    cap_id bigint;
BEGIN
    SELECT c.person_id INTO cap_id
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id
    WHERE l.provider_subject = subject;
    IF cap_id IS NULL THEN RETURN NULL; END IF;
    RETURN coalesce((
        SELECT jsonb_agg(fulfillment.vehicle_safety_hold_json(h) ORDER BY (h.released_at IS NULL) DESC, h.id DESC)
        FROM (
            SELECT * FROM fulfillment.vehicle_safety_holds
            WHERE captain_person_id = cap_id
            ORDER BY (released_at IS NULL) DESC, id DESC
            LIMIT 100
        ) h
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.captain_vehicle_safety_holds(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.captain_vehicle_safety_holds(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.operator_vehicle_safety_holds(subject uuid, captain bigint) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
BEGIN
    IF fulfillment.maintenance_operator(subject) IS NULL THEN RETURN NULL; END IF;
    IF captain IS NOT NULL AND captain < 1 THEN
        RAISE EXCEPTION 'invalid captain id' USING ERRCODE = '22023';
    END IF;
    RETURN coalesce((
        SELECT jsonb_agg(fulfillment.vehicle_safety_hold_json(h) ORDER BY (h.released_at IS NULL) DESC, h.id DESC)
        FROM (
            SELECT * FROM fulfillment.vehicle_safety_holds
            WHERE captain IS NULL OR captain_person_id = captain
            ORDER BY (released_at IS NULL) DESC, id DESC
            LIMIT 100
        ) h
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.operator_vehicle_safety_holds(uuid, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.operator_vehicle_safety_holds(uuid, bigint) TO scope_runtime;

-- Enforce authorized vehicle safety holds in fulfillment.transition while preserving
-- Captain account eligibility, personal maintenance reminders, and active custody.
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
        ) THEN RETURN ord.revision; END IF;
        RETURN -1;
    END IF;

    IF ord.status <> 'ready' THEN RETURN -1; END IF;

    IF action = 'request' AND (task.order_id IS NULL OR task.stage = 'withdrawn' OR
       (task.stage = 'offered' AND task.offer_expires_at <= clock_timestamp())) THEN
        IF ord.handover_method IS DISTINCT FROM 'delivery' THEN RETURN -1; END IF;
        IF NOT EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text)
           AND NOT finance.platform_cash_selected(target_order) THEN RETURN -1; END IF;
        IF NOT EXISTS (SELECT FROM fulfillment.captains c
               LEFT JOIN fulfillment.memberships ms ON ms.person_id=c.person_id
                   AND ms.store_id=ord.store_id AND ms.active
               WHERE c.active AND c.person_id NOT IN (actor,owner_person)
                 AND c.available_until > clock_timestamp()
                 AND (ord.delivery_source='bthwani' OR ms.person_id IS NOT NULL)
                 AND NOT EXISTS (
                     SELECT 1 FROM fulfillment.vehicle_safety_holds h
                     WHERE h.captain_person_id = c.person_id AND h.released_at IS NULL
                 ))
        THEN RETURN -1; END IF;
        INSERT INTO fulfillment.deliveries(order_id,stage,offer_expires_at)
        VALUES (target_order,'offered',clock_timestamp() + offer_window)
        ON CONFLICT (order_id) DO UPDATE SET stage = 'offered', offer_expires_at = excluded.offer_expires_at;
    ELSIF action = 'withdraw' AND task.stage = 'offered' THEN
        UPDATE fulfillment.deliveries SET stage = 'withdrawn', offer_expires_at = NULL WHERE order_id = target_order;
    ELSIF action = 'claim' AND task.stage = 'offered' THEN
        IF ord.handover_method IS DISTINCT FROM 'delivery' OR task.offer_expires_at <= clock_timestamp() THEN RETURN -1; END IF;
        IF finance.platform_cash_selected(target_order) AND
           NOT finance.reserve_platform_cod(target_order, actor, ord.revision + 1) THEN RETURN -1; END IF;
        UPDATE fulfillment.deliveries SET stage = 'assigned', captain_id = actor, offer_expires_at = NULL
        WHERE order_id = target_order AND offer_expires_at > clock_timestamp();
        IF NOT FOUND THEN
            -- The offer may expire while waiting for the coverage account.
            PERFORM finance.release_platform_cod(target_order);
            RETURN -1;
        END IF;
    ELSIF action = 'decline' AND task.stage = 'assigned' THEN
        PERFORM finance.release_platform_cod(target_order);
        UPDATE fulfillment.deliveries SET stage='withdrawn', captain_id=NULL, offer_expires_at=NULL
        WHERE order_id=target_order;
    ELSIF action = 'reoffer' AND task.stage IN ('assigned','authorized') THEN
        PERFORM finance.release_platform_cod(target_order);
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
        PERFORM 1 FROM fulfillment.captain_vehicles v
        WHERE v.captain_person_id = task.captain_id FOR SHARE;
        IF EXISTS (
            SELECT 1 FROM fulfillment.vehicle_safety_holds h
            WHERE h.captain_person_id = task.captain_id AND h.released_at IS NULL
        ) THEN RETURN -1; END IF;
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
-- Preserve safety hold history and active enforcement through forward recovery.
