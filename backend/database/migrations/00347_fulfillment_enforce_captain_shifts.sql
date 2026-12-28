-- +goose Up
-- A recorded shift establishes a schedule. Captains without a schedule retain manual availability.
-- Assignment rechecks under the same lock used by shift scheduling.
-- +goose StatementBegin
CREATE FUNCTION fulfillment.captain_shift_allows_assignment(captain bigint) RETURNS boolean
 LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT NOT EXISTS (SELECT FROM fulfillment.captain_shifts WHERE captain_person_id=captain)
 OR EXISTS (SELECT FROM fulfillment.captain_shifts WHERE captain_person_id=captain
  AND state='active' AND starts_at<=clock_timestamp() AND ends_at>clock_timestamp());
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.captain_shift_allows_assignment(captain bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.captain_shift_allows_assignment(captain bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.guard_scheduled_assignment() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE captain bigint;
BEGIN
 IF TG_TABLE_SCHEMA='mobility' THEN
  IF TG_OP='UPDATE' AND NEW.captain_person_id IS NOT DISTINCT FROM OLD.captain_person_id THEN RETURN NEW; END IF;
  captain:=NEW.captain_person_id;
 ELSE
  IF NEW.stage NOT IN ('assigned','authorized','picked_up') THEN RETURN NEW; END IF;
  IF TG_OP='UPDATE' AND NEW.captain_id IS NOT DISTINCT FROM OLD.captain_id THEN RETURN NEW; END IF;
  captain:=NEW.captain_id;
 END IF;
 IF captain IS NULL THEN RETURN NEW; END IF;
 PERFORM 1 FROM fulfillment.captains WHERE person_id=captain FOR SHARE;
 PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.captain_shifts:'||captain::text,0));
 IF NOT fulfillment.captain_shift_allows_assignment(captain) THEN
  RAISE EXCEPTION 'Captain is outside the active shift' USING ERRCODE='40001';
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.guard_scheduled_assignment() FROM PUBLIC;



-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.transition_captain_shift(subject uuid, p_shift_id bigint, p_expected_revision integer, p_action text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    is_op boolean := false;
    now_ts timestamp with time zone := clock_timestamp();
    s fulfillment.captain_shifts%ROWTYPE;
    c fulfillment.captains%ROWTYPE;
    next_state text;
BEGIN
    SELECT l.person_id INTO actor
    FROM identity.identity_links l
    WHERE l.provider_subject = subject
    FOR SHARE;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    SELECT EXISTS (
        SELECT 1 FROM operators.operators o
        WHERE o.person_id = actor AND o.state = 'active'
    ) INTO is_op;

    IF p_shift_id IS NULL OR p_shift_id < 1
       OR p_expected_revision IS NULL OR p_expected_revision < 1
       OR p_action NOT IN ('start', 'complete', 'cancel') THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT * INTO s
    FROM fulfillment.captain_shifts
    WHERE id = p_shift_id
    FOR UPDATE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    IF NOT is_op AND s.captain_person_id <> actor THEN
        RETURN '403'::jsonb;
    END IF;

    IF s.revision <> p_expected_revision THEN
        RETURN '409'::jsonb;
    END IF;

    PERFORM 1 FROM fulfillment.captains WHERE person_id=s.captain_person_id FOR UPDATE;
    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.captain_shifts:'||s.captain_person_id::text,0));
    now_ts:=clock_timestamp();
    IF p_action = 'start' THEN
        IF s.state <> 'scheduled' OR now_ts < s.starts_at OR now_ts >= s.ends_at THEN RETURN '409'::jsonb; END IF;
        SELECT * INTO c FROM fulfillment.captains WHERE person_id = s.captain_person_id FOR UPDATE;
        IF NOT FOUND OR NOT c.active THEN RETURN '409'::jsonb; END IF;
        next_state := 'active';
        UPDATE fulfillment.captains
        SET available_until = s.ends_at,
            availability_revision = availability_revision + 1
        WHERE person_id = s.captain_person_id;
    ELSIF p_action = 'complete' THEN
        IF s.state <> 'active' THEN RETURN '409'::jsonb; END IF;
        next_state := 'completed';
    ELSE
        IF s.state NOT IN ('scheduled', 'active') THEN RETURN '409'::jsonb; END IF;
        next_state := 'cancelled';
    END IF;

    IF s.state='active' AND next_state IN ('completed','cancelled') THEN
        UPDATE fulfillment.captains SET available_until=NULL, availability_revision=availability_revision+1
        WHERE person_id=s.captain_person_id;
    END IF;
    UPDATE fulfillment.captain_shifts
    SET state = next_state,
        revision = revision + 1,
        updated_at = now_ts
    WHERE id = s.id
    RETURNING * INTO s;

    RETURN fulfillment.captain_shift_json(s);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.transition_captain_shift(subject uuid, p_shift_id bigint, p_expected_revision integer, p_action text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.transition_captain_shift(subject uuid, p_shift_id bigint, p_expected_revision integer, p_action text) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.set_availability(subject uuid, expected bigint, duration_minutes integer) RETURNS bigint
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

    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.captain_shifts:'||captain.person_id::text,0));
    IF duration_minutes>0 AND NOT fulfillment.captain_shift_allows_assignment(captain.person_id) THEN RETURN -1; END IF;
    UPDATE fulfillment.captains
    SET availability_revision = expected + 1, last_minutes = duration_minutes,
        available_until = CASE WHEN duration_minutes > 0 THEN least(clock_timestamp() + make_interval(mins => duration_minutes),
          coalesce((SELECT ends_at FROM fulfillment.captain_shifts WHERE captain_person_id=captain.person_id
            AND state='active' AND starts_at<=clock_timestamp() AND ends_at>clock_timestamp()),'infinity'::timestamptz)) END
    WHERE person_id = captain.person_id;
    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.set_availability(subject uuid, expected bigint, duration_minutes integer) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.set_availability(subject uuid, expected bigint, duration_minutes integer) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.list_store_bthwani_candidates(subject uuid, target_store bigint) RETURNS jsonb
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
        SELECT c.person_id, c.available_until, v.vehicle_type, v.id AS vehicle_id
        FROM fulfillment.captains c
        LEFT JOIN fulfillment.vehicle_registry_selections sel ON sel.captain_person_id = c.person_id
        LEFT JOIN fulfillment.registered_vehicles v ON v.id = sel.vehicle_id AND v.captain_person_id = c.person_id
        WHERE c.active AND fulfillment.captain_shift_allows_assignment(c.person_id) AND c.person_id <> owner_person AND c.available_until > clock_timestamp()
          AND (v.id IS NULL OR NOT EXISTS (SELECT FROM fulfillment.registered_vehicle_holds h
              WHERE h.vehicle_id = v.id AND h.released_at IS NULL))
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
CREATE OR REPLACE FUNCTION fulfillment.offer_to_bthwani_captain(subject uuid, target_store bigint, target_order bigint, expected bigint, selected_captain bigint) RETURNS bigint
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
    WHERE c.person_id = selected_captain AND c.active AND fulfillment.captain_shift_allows_assignment(c.person_id) AND c.available_until > clock_timestamp()
    FOR SHARE OF c;
    IF NOT FOUND THEN RETURN -1; END IF;
    IF gate_active THEN
        SELECT * INTO eligible FROM fulfillment.eligible_store_vehicle(selected_captain);
        IF NOT FOUND THEN RETURN -1; END IF;
        t_vid := eligible.vehicle_id;
        t_srev := eligible.selection_revision;
        t_irev := eligible.identity_revision;
    ELSE
        IF EXISTS (
            SELECT 1 FROM fulfillment.vehicle_registry_selections sel
            JOIN fulfillment.registered_vehicle_holds h ON h.vehicle_id = sel.vehicle_id AND h.released_at IS NULL
            WHERE sel.captain_person_id = selected_captain
        ) THEN RETURN -1; END IF;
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
CREATE OR REPLACE FUNCTION fulfillment.list_operator_peak_dispatch_candidates(subject uuid, target_order bigint) RETURNS jsonb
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
    IF ord.delivery_source IS NULL THEN RETURN '409'::jsonb; END IF;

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
        WHERE c.active AND fulfillment.captain_shift_allows_assignment(c.person_id)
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
CREATE OR REPLACE FUNCTION fulfillment.dispatch_radius_snapshot(r fulfillment.dispatch_search_rings) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    WITH eligible AS (
        SELECT c.person_id AS captain_id,
               round(geography.haversine_meters(r.origin_latitude, r.origin_longitude, c.last_heartbeat_lat, c.last_heartbeat_lng))::integer AS distance_meters
        FROM fulfillment.captains c
        WHERE c.active AND fulfillment.captain_shift_allows_assignment(c.person_id)
          AND c.available_until IS NOT NULL
          AND c.available_until > clock_timestamp()
          AND NOT c.stale_location_excluded
          AND c.last_heartbeat_lat IS NOT NULL
          AND c.last_heartbeat_lng IS NOT NULL
          AND geography.haversine_meters(r.origin_latitude, r.origin_longitude, c.last_heartbeat_lat, c.last_heartbeat_lng) <= r.current_radius_meters
        ORDER BY distance_meters ASC, c.person_id ASC
        LIMIT 25
    )
    SELECT jsonb_build_object(
        'orderId', r.order_id,
        'baseRadiusMeters', r.base_radius_meters,
        'stepMeters', r.step_meters,
        'maxRadiusMeters', r.max_radius_meters,
        'expansionStep', r.expansion_step,
        'currentRadiusMeters', r.current_radius_meters,
        'atMaxRadius', (r.current_radius_meters >= r.max_radius_meters),
        'lastExpandedAt', r.last_expanded_at,
        'revision', r.revision,
        'matchedCaptainCount', (SELECT count(*)::integer FROM eligible),
        'candidates', coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'captainId', e.captain_id,
                'distanceMeters', e.distance_meters
            ) ORDER BY e.distance_meters ASC, e.captain_id ASC)
            FROM eligible e
        ), '[]'::jsonb)
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.dispatch_radius_snapshot(r fulfillment.dispatch_search_rings) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.dispatch_radius_snapshot(r fulfillment.dispatch_search_rings) TO scope_runtime;


-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.schedule_captain_shift(subject uuid, p_captain_id bigint, p_starts_at timestamp with time zone, p_ends_at timestamp with time zone, p_note text DEFAULT NULL) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    now_ts timestamp with time zone := clock_timestamp();
    norm_note text := nullif(btrim(coalesce(p_note, '')), '');
    c fulfillment.captains%ROWTYPE;
    s fulfillment.captain_shifts%ROWTYPE;
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF p_captain_id IS NULL OR p_captain_id < 1
       OR p_starts_at IS NULL OR p_ends_at IS NULL
       OR p_ends_at <= p_starts_at
       OR (p_ends_at - p_starts_at) > interval '16 hours'
       OR (norm_note IS NOT NULL AND (char_length(norm_note) > 240 OR norm_note ~ '[[:cntrl:]]')) THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT * INTO c
    FROM fulfillment.captains
    WHERE person_id = p_captain_id
    FOR UPDATE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
    IF NOT c.active THEN RETURN '409'::jsonb; END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.captain_shifts:' || p_captain_id::text, 0));

    IF EXISTS (
        SELECT 1
        FROM fulfillment.captain_shifts ex
        WHERE ex.captain_person_id = p_captain_id
          AND ex.state IN ('scheduled', 'active')
          AND ex.starts_at < p_ends_at
          AND ex.ends_at > p_starts_at
    ) THEN
        RETURN '409'::jsonb;
    END IF;

    INSERT INTO fulfillment.captain_shifts (
        captain_person_id, starts_at, ends_at, state, note, created_by, revision, created_at, updated_at
    ) VALUES (
        p_captain_id, p_starts_at, p_ends_at, 'scheduled', norm_note, actor, 1, now_ts, now_ts
    )
    RETURNING * INTO s;

    IF NOT fulfillment.captain_shift_allows_assignment(p_captain_id) THEN
        UPDATE fulfillment.captains SET available_until=NULL, last_minutes=NULL,
          availability_revision=availability_revision+1 WHERE person_id=p_captain_id AND available_until IS NOT NULL;
    END IF;
    RETURN fulfillment.captain_shift_json(s);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.schedule_captain_shift(subject uuid, p_captain_id bigint, p_starts_at timestamp with time zone, p_ends_at timestamp with time zone, p_note text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.schedule_captain_shift(subject uuid, p_captain_id bigint, p_starts_at timestamp with time zone, p_ends_at timestamp with time zone, p_note text) TO scope_runtime;


CREATE OR REPLACE VIEW fulfillment.captain_tasks AS
 SELECT l.provider_subject,
    o.id AS order_id,
    o.store_id,
    d.stage,
    o.revision
   FROM ((((((fulfillment.deliveries d
     JOIN commerce.orders o ON ((o.id = d.order_id)))
     JOIN merchants.store_owners so ON ((so.store_id = o.store_id)))
     JOIN merchants.merchants m ON ((m.id = so.merchant_id)))
     JOIN fulfillment.captains c ON (c.active))
     LEFT JOIN fulfillment.memberships ms ON (((ms.person_id = c.person_id) AND (ms.store_id = o.store_id) AND ms.active)))
     JOIN identity.identity_links l ON ((l.person_id = c.person_id)))
  WHERE ((o.status = 'ready'::text) AND ((c.person_id <> o.customer_person_id) AND (c.person_id <> m.person_id)) AND ((o.delivery_source = 'bthwani'::text) OR (ms.person_id IS NOT NULL) OR ((d.stage = 'picked_up'::text) AND (d.captain_id = c.person_id))) AND ((d.captain_id = c.person_id) OR ((d.stage = 'offered'::text) AND (m.state = 'active'::text) AND (d.offer_expires_at > statement_timestamp()) AND (c.available_until > statement_timestamp()) AND fulfillment.captain_shift_allows_assignment(c.person_id) AND ((d.target_captain_id IS NULL) OR (d.target_captain_id = c.person_id)) AND (NOT (EXISTS ( SELECT 1
           FROM (fulfillment.vehicle_registry_selections sel
             JOIN fulfillment.registered_vehicle_holds h ON (((h.vehicle_id = sel.vehicle_id) AND (h.released_at IS NULL))))
          WHERE (sel.captain_person_id = c.person_id)))))));
