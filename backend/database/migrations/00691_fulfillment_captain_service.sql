-- +goose Up
-- Existing accounts require an explicit service decision before receiving new work.
ALTER TABLE fulfillment.captains ADD COLUMN service text
 CHECK (service IN ('delivery','passenger')),
 ADD COLUMN requested_service text CHECK (requested_service IN ('delivery','passenger')),
 ADD COLUMN service_requested_at timestamptz,
 ADD CONSTRAINT captain_service_request_time CHECK ((requested_service IS NULL) = (service_requested_at IS NULL));
CREATE TABLE fulfillment.captain_service_decisions (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 captain_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
 operator_id bigint NOT NULL REFERENCES identity.people(id),
 previous_service text,
 service text NOT NULL CHECK (service IN ('delivery','passenger')),
 decision text NOT NULL DEFAULT 'approved' CHECK (decision IN ('approved','rejected')),
 decided_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
-- +goose StatementBegin
CREATE FUNCTION fulfillment.captain_service_allows(captain bigint, kind text) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce((SELECT active AND CASE
  WHEN kind='ride' THEN service='passenger'
  WHEN kind IN ('store','parcel','shopping') THEN service='delivery' AND EXISTS (
   SELECT FROM fulfillment.vehicle_registry_selections sel JOIN fulfillment.registered_vehicles v ON v.id=sel.vehicle_id
   WHERE sel.captain_person_id=captain AND v.captain_person_id=captain
    AND v.vehicle_type='motorcycle' AND v.verification_state='verified'
    AND NOT EXISTS (SELECT FROM fulfillment.registered_vehicle_holds h WHERE h.vehicle_id=v.id AND h.released_at IS NULL)
  )
  ELSE false END FROM fulfillment.captains WHERE person_id=captain),false);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.captain_service_allows(captain bigint, kind text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.captain_service_allows(captain bigint, kind text) TO scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION fulfillment.change_captain_service(captain bigint, actor bigint, next_service text) RETURNS boolean
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE previous text;
BEGIN
 IF next_service IS NULL OR next_service NOT IN ('delivery','passenger') THEN RETURN false; END IF;
 SELECT service INTO previous FROM fulfillment.captains WHERE person_id=captain FOR UPDATE;
 IF NOT FOUND THEN RETURN false; END IF;
 IF previous IS NOT DISTINCT FROM next_service THEN RETURN true; END IF;
 IF EXISTS (SELECT FROM fulfillment.deliveries WHERE captain_id=captain AND stage IN ('assigned','authorized','picked_up'))
 OR EXISTS (SELECT FROM mobility.rides WHERE captain_person_id=captain AND status IN ('assigned','arrived','in_progress'))
 OR EXISTS (SELECT FROM logistics.parcel_requests WHERE captain_person_id=captain AND status IN ('accepted','in_transit','exception'))
 OR EXISTS (SELECT FROM fulfillment.shopping_groups WHERE captain_person_id=captain AND state IN ('offered','accepted'))
 THEN RETURN false; END IF;
 UPDATE fulfillment.captains SET service=next_service, requested_service=NULL, service_requested_at=NULL, available_until=NULL,
  availability_revision=availability_revision+1, last_minutes=NULL WHERE person_id=captain;
 INSERT INTO fulfillment.captain_service_decisions(captain_id,operator_id,previous_service,service)
 VALUES(captain,actor,previous,next_service);
 RETURN true;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.change_captain_service(captain bigint, actor bigint, next_service text) FROM PUBLIC;
-- +goose StatementBegin
CREATE FUNCTION fulfillment.request_captain_service(subject uuid, next_service text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE c fulfillment.captains;
BEGIN
 IF next_service IS NULL OR next_service NOT IN ('delivery','passenger') THEN RETURN '400'::jsonb; END IF;
 SELECT f.* INTO c FROM fulfillment.captains f JOIN identity.identity_links l ON l.person_id=f.person_id
 WHERE l.provider_subject=subject AND f.active FOR UPDATE OF f FOR SHARE OF l;
 IF NOT FOUND THEN RETURN '403'::jsonb; END IF;
 IF c.service IS NULL OR c.service=next_service THEN RETURN '409'::jsonb; END IF;
 IF c.requested_service IS DISTINCT FROM next_service THEN
  UPDATE fulfillment.captains SET requested_service=next_service,service_requested_at=clock_timestamp()
  WHERE person_id=c.person_id;
 END IF;
 RETURN jsonb_build_object('service',next_service);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.request_captain_service(subject uuid, next_service text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.request_captain_service(subject uuid, next_service text) TO scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION fulfillment.reject_captain_service_request(captain bigint, actor bigint) RETURNS void
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 INSERT INTO fulfillment.captain_service_decisions(captain_id,operator_id,previous_service,service,decision)
 SELECT person_id,actor,service,requested_service,'rejected' FROM fulfillment.captains
 WHERE person_id=captain AND requested_service IS NOT NULL;
 UPDATE fulfillment.captains SET requested_service=NULL,service_requested_at=NULL WHERE person_id=captain;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.reject_captain_service_request(captain bigint, actor bigint) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.guard_vehicle_assignment_task() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    v_task_kind text;
    v_task_id bigint;
    v_captain bigint;
    v_previous_captain bigint;
    v_reservation bigint;
    v_previous_reservation bigint;
    v_task_revision bigint;
    v_is_active boolean;
    v_was_active boolean := false;
    v_gate_active boolean;
BEGIN
    IF TG_TABLE_NAME = 'deliveries' THEN
        v_task_kind := 'store'; v_task_id := NEW.order_id; v_captain := NEW.captain_id;
        v_reservation := NEW.reservation_id;
        v_is_active := NEW.stage IN ('assigned', 'authorized', 'picked_up');
        IF TG_OP = 'UPDATE' THEN
            v_was_active := OLD.stage IN ('assigned', 'authorized', 'picked_up');
            v_previous_captain := OLD.captain_id; v_previous_reservation := OLD.reservation_id;
        END IF;
    ELSIF TG_TABLE_NAME = 'rides' THEN
        v_task_kind := 'ride'; v_task_id := NEW.id; v_captain := NEW.captain_person_id;
        v_reservation := NEW.reservation_id; v_task_revision := NEW.revision;
        v_is_active := NEW.status IN ('assigned', 'arrived', 'in_progress');
        IF TG_OP = 'UPDATE' THEN
            v_was_active := OLD.status IN ('assigned', 'arrived', 'in_progress');
            v_previous_captain := OLD.captain_person_id; v_previous_reservation := OLD.reservation_id;
        END IF;
    ELSE
        v_task_kind := 'parcel'; v_task_id := NEW.id; v_captain := NEW.captain_person_id;
        v_reservation := NEW.reservation_id; v_task_revision := NEW.revision;
        v_is_active := NEW.status IN ('accepted', 'in_transit', 'exception');
        IF TG_OP = 'UPDATE' THEN
            v_was_active := OLD.status IN ('accepted', 'in_transit', 'exception');
            v_previous_captain := OLD.captain_person_id; v_previous_reservation := OLD.reservation_id;
        END IF;
    END IF;
    IF v_is_active AND v_captain IS NOT NULL AND
       (NOT v_was_active OR v_captain IS DISTINCT FROM v_previous_captain) THEN
        PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.captain_assignment:'||v_captain::text,0));
    END IF;
    IF v_is_active AND v_captain IS NOT NULL AND
       (NOT v_was_active OR v_captain IS DISTINCT FROM v_previous_captain) THEN
        PERFORM 1 FROM fulfillment.captains WHERE person_id=v_captain FOR SHARE;
        IF NOT fulfillment.captain_service_allows(v_captain,v_task_kind) THEN
            RAISE EXCEPTION 'Captain service does not allow this assignment' USING ERRCODE='40001';
        END IF;
    END IF;
    SELECT active INTO v_gate_active FROM fulfillment.vehicle_assignment_activation WHERE id = 1 FOR SHARE;
    IF NOT v_gate_active THEN RETURN NEW; END IF;
    IF v_was_active THEN
        IF v_is_active AND (v_captain, v_reservation) IS DISTINCT FROM (v_previous_captain, v_previous_reservation) THEN
            RAISE EXCEPTION 'active assignment binding cannot change' USING ERRCODE = '40001';
        END IF;
        IF NOT v_is_active THEN
            IF v_previous_reservation IS NOT NULL THEN
                IF NOT EXISTS (SELECT FROM fulfillment.vehicle_assignment_reservations r
                    WHERE r.id = v_previous_reservation AND r.kind = v_task_kind AND r.task_id = v_task_id
                      AND r.captain_person_id = v_previous_captain AND r.released_at IS NOT NULL) THEN
                    RAISE EXCEPTION 'assignment must be released before leaving custody' USING ERRCODE = '40001';
                END IF;
            END IF;
            RETURN NEW;
        END IF;
    ELSIF NOT v_is_active THEN
        RETURN NEW;
    END IF;
    IF v_task_kind = 'store' THEN
        SELECT revision + 1 INTO v_task_revision FROM commerce.orders WHERE id = v_task_id;
    END IF;
    IF v_reservation IS NULL OR NOT EXISTS (
        SELECT FROM fulfillment.vehicle_assignment_reservations r
        WHERE r.id = v_reservation AND r.kind = v_task_kind AND r.task_id = v_task_id
          AND r.captain_person_id = v_captain AND r.released_at IS NULL
          AND (v_was_active OR r.claim_revision = v_task_revision)
    ) THEN
        RAISE EXCEPTION 'active assignment requires a matching vehicle reservation' USING ERRCODE = '40001';
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.guard_vehicle_assignment_task() FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.shopping_vehicle_snapshot(captain bigint, own_reservation bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE c fulfillment.captains; sel fulfillment.vehicle_registry_selections;
 v fulfillment.registered_vehicles; experience bigint; pol bigint;
BEGIN
 SELECT * INTO c FROM fulfillment.captains WHERE person_id=captain;
 IF NOT FOUND OR NOT fulfillment.captain_service_allows(captain,'shopping') OR NOT c.active OR c.available_until IS NULL OR c.available_until<=clock_timestamp() THEN RETURN NULL; END IF;
 SELECT * INTO sel FROM fulfillment.vehicle_registry_selections WHERE captain_person_id=captain;
 IF NOT FOUND OR sel.vehicle_id IS NULL THEN RETURN NULL; END IF;
 SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id=sel.vehicle_id;
 IF NOT FOUND OR v.captain_person_id<>captain OR v.verification_state<>'verified' THEN RETURN NULL; END IF;
 IF EXISTS (SELECT FROM fulfillment.registered_vehicle_holds WHERE vehicle_id=v.id AND released_at IS NULL)
 OR EXISTS (SELECT FROM fulfillment.vehicle_assignment_reservations WHERE captain_person_id=captain AND released_at IS NULL
  AND id IS DISTINCT FROM own_reservation)
 OR (own_reservation IS NOT NULL AND NOT EXISTS (SELECT FROM fulfillment.vehicle_assignment_reservations
  WHERE id=own_reservation AND captain_person_id=captain AND vehicle_id=v.id AND kind='shopping'
   AND released_at IS NULL AND selection_revision=sel.revision AND identity_revision=v.identity_revision))
 THEN RETURN NULL; END IF;
 SELECT count(*) INTO experience FROM fulfillment.deliveries WHERE captain_id=captain AND stage='delivered';
 IF experience=0 THEN RETURN NULL; END IF;
 BEGIN
  pol:=fulfillment.vehicle_assignment_policy_snapshot('shopping',v);
 EXCEPTION WHEN serialization_failure THEN RETURN NULL; END;
 RETURN jsonb_build_object('captainPersonId',captain,'vehicleId',v.id,'vehicleType',v.vehicle_type,
  'selectionRevision',sel.revision,'identityRevision',v.identity_revision,'completedStoreMissions',experience);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.shopping_vehicle_snapshot(captain bigint, own_reservation bigint) FROM PUBLIC;
CREATE OR REPLACE VIEW fulfillment.captain_tasks AS
 SELECT l.provider_subject,o.id AS order_id,o.store_id,d.stage,o.revision
 FROM fulfillment.deliveries d
 JOIN commerce.orders o ON o.id=d.order_id
 JOIN merchants.store_owners so ON so.store_id=o.store_id
 JOIN merchants.merchants m ON m.id=so.merchant_id
 JOIN fulfillment.captains c ON c.active OR
  (d.stage='picked_up' AND d.captain_id=c.person_id AND coalesce(
   (SELECT h.action='hold' FROM commerce.order_safety_commands h WHERE h.order_id=o.id ORDER BY h.version DESC LIMIT 1),false))
 LEFT JOIN fulfillment.memberships ms ON ms.person_id=c.person_id AND ms.store_id=o.store_id AND ms.active
 JOIN identity.identity_links l ON l.person_id=c.person_id
 WHERE o.status='ready' AND c.person_id<>o.customer_person_id AND c.person_id<>m.person_id
 AND (o.delivery_source='bthwani' OR ms.person_id IS NOT NULL OR (d.stage='picked_up' AND d.captain_id=c.person_id))
 AND (d.captain_id=c.person_id OR
  (c.active AND fulfillment.captain_service_allows(c.person_id,'store') AND d.stage='offered' AND m.state='active' AND d.offer_expires_at>statement_timestamp()
   AND c.available_until>statement_timestamp() AND fulfillment.captain_shift_allows_assignment(c.person_id)
   AND (d.target_captain_id IS NULL OR d.target_captain_id=c.person_id)
   AND NOT EXISTS(SELECT FROM fulfillment.vehicle_registry_selections sel
     JOIN fulfillment.registered_vehicle_holds h ON h.vehicle_id=sel.vehicle_id AND h.released_at IS NULL
     WHERE sel.captain_person_id=c.person_id)));

CREATE OR REPLACE VIEW fulfillment.captain_availability AS
 SELECT l.provider_subject,c.availability_revision,
  greatest(0,ceil(extract(epoch FROM (c.available_until-statement_timestamp()))))::bigint AS remaining_seconds,
  CASE WHEN c.active THEN coalesce(c.service,'unassigned') ELSE 'unassigned' END AS service,
  coalesce(c.requested_service,'none') AS requested_service
 FROM fulfillment.captains c JOIN identity.identity_links l ON l.person_id=c.person_id;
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
        WHERE c.active AND fulfillment.captain_service_allows(c.person_id,'store') AND fulfillment.captain_shift_allows_assignment(c.person_id) AND c.person_id <> owner_person AND c.available_until > clock_timestamp()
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
        WHERE c.active AND fulfillment.captain_service_allows(c.person_id,'store') AND fulfillment.captain_shift_allows_assignment(c.person_id)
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
    WHERE c.person_id = selected_captain AND fulfillment.captain_service_allows(c.person_id,'store') AND c.active AND fulfillment.captain_shift_allows_assignment(c.person_id) AND c.available_until > clock_timestamp()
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
    IF duration_minutes>0 AND (captain.service IS NULL OR NOT fulfillment.captain_shift_allows_assignment(captain.person_id)) THEN RETURN -1; END IF;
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

ALTER TABLE fulfillment.captain_join_requests ADD COLUMN requested_service text CHECK (requested_service IN ('delivery','passenger'));
-- +goose StatementBegin
CREATE FUNCTION fulfillment.submit_captain_join_with_service(request_id uuid, full_name text, phone text, city text, vehicle text, note text, acknowledged boolean, service text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb; existing_service text;
BEGIN
 IF service IS NULL OR service NOT IN ('delivery','passenger') OR (service='delivery' AND vehicle<>'motorcycle') THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.captain_join_request:'||request_id::text,0));
 SELECT r.requested_service INTO existing_service FROM fulfillment.captain_join_requests r WHERE r.request_id=submit_captain_join_with_service.request_id;
 IF FOUND AND existing_service IS DISTINCT FROM service THEN RETURN '409'::jsonb; END IF;
 result:=fulfillment.submit_captain_join_request(request_id,full_name,phone,city,vehicle,note,acknowledged);
 IF result->>'id' IS NOT NULL THEN
  UPDATE fulfillment.captain_join_requests r SET requested_service=service WHERE r.id=(result->>'id')::bigint;
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.submit_captain_join_with_service(request_id uuid, full_name text, phone text, city text, vehicle text, note text, acknowledged boolean, service text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.submit_captain_join_with_service(request_id uuid, full_name text, phone text, city text, vehicle text, note text, acknowledged boolean, service text) TO scope_runtime;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.captain_join_request_json(r fulfillment.captain_join_requests) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', r.id,
        'fullName', r.full_name,
        'phone', r.phone,
        'city', r.city,
        'vehicleType', r.vehicle_type,
        'requestedService', r.requested_service,
        'experienceNote', r.experience_note,
        'purposeAcknowledged', r.purpose_acknowledged,
        'status', r.status,
        'revision', r.revision,
        'decidedByPersonId', r.decided_by_person_id,
        'decidedAt', r.decided_at,
        'decisionNote', r.decision_note,
        'createdAt', r.created_at,
        'updatedAt', r.updated_at,
        'contactAttempts', coalesce((
            SELECT jsonb_agg(
                jsonb_build_object(
                    'id', a.id,
                    'operatorPersonId', a.operator_person_id,
                    'channel', a.channel,
                    'outcome', a.outcome,
                    'note', a.note,
                    'createdAt', a.created_at
                )
                ORDER BY a.created_at DESC, a.id DESC
            )
            FROM fulfillment.captain_join_contact_attempts a
            WHERE a.join_request_id = r.id
        ), '[]'::jsonb)
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.captain_join_request_json(r fulfillment.captain_join_requests) FROM PUBLIC;
