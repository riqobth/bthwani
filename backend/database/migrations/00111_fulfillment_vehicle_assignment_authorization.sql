-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.guard_captain_assignment() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF TG_OP='UPDATE' AND NEW.assignment_fenced IS DISTINCT FROM OLD.assignment_fenced THEN
  RAISE EXCEPTION 'assignment fence cannot be changed' USING ERRCODE='23514';
 END IF;
 IF NEW.stage NOT IN ('assigned','authorized','picked_up') THEN RETURN NEW; END IF;
 IF TG_OP='UPDATE' THEN
  IF OLD.captain_id IS NOT DISTINCT FROM NEW.captain_id
   AND OLD.stage IN ('assigned','authorized','picked_up') THEN RETURN NEW; END IF;
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.captain_assignment:'||NEW.captain_id::text,0));
 IF EXISTS (SELECT FROM fulfillment.deliveries d WHERE d.captain_id=NEW.captain_id
   AND d.stage IN ('assigned','authorized','picked_up') AND d.order_id<>NEW.order_id) THEN
  RAISE EXCEPTION 'Captain has an active assignment' USING ERRCODE='23505';
 END IF;
 NEW.assignment_fenced:=true;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.guard_captain_assignment() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.guard_vehicle_assignment_task() RETURNS trigger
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
        IF EXISTS (SELECT FROM fulfillment.shopping_legacy_custody
            WHERE person_id=v_captain AND old_state IN ('grouped_assigned','delivered') AND resolved_at IS NULL) THEN
            RAISE EXCEPTION 'Captain has unresolved shopping custody' USING ERRCODE='40001';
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
            ELSIF NOT EXISTS (SELECT FROM fulfillment.legacy_active_task_inventory i
                WHERE i.kind = v_task_kind AND i.task_id = v_task_id
                  AND i.captain_person_id = v_previous_captain AND i.resolved_at IS NOT NULL) THEN
                RAISE EXCEPTION 'legacy assignment must be resolved' USING ERRCODE = '40001';
            END IF;
            RETURN NEW;
        END IF;
        IF v_previous_reservation IS NULL AND EXISTS (
            SELECT FROM fulfillment.legacy_active_task_inventory i WHERE i.kind = v_task_kind
              AND i.task_id = v_task_id AND i.captain_person_id = v_captain AND i.resolved_at IS NULL
        ) THEN RETURN NEW; END IF;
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
CREATE FUNCTION fulfillment.vehicle_assignment_actor(subject uuid, required_role text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint;
BEGIN
    SELECT l.person_id INTO actor
    FROM identity.identity_links l
    WHERE l.provider_subject = subject
    FOR SHARE OF l;
    IF actor IS NULL THEN RETURN NULL; END IF;
    IF required_role = 'safety' THEN
        PERFORM 1 FROM fulfillment.vehicle_safety_officers g WHERE g.person_id = actor AND g.active FOR SHARE;
    ELSIF required_role = 'policy' THEN
        PERFORM 1 FROM fulfillment.vehicle_policy_publishers g WHERE g.person_id = actor AND g.active FOR SHARE;
    ELSIF required_role = 'operator' THEN
        PERFORM 1 FROM fulfillment.vehicle_assignment_operators g WHERE g.person_id = actor AND g.active FOR SHARE;
    ELSIF required_role = 'document_reviewer' THEN
        PERFORM 1 FROM fulfillment.vehicle_assignment_document_reviewers g WHERE g.person_id = actor AND g.active FOR SHARE;
    ELSE
        RETURN NULL;
    END IF;
    IF NOT FOUND THEN RETURN NULL; END IF;
    RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.vehicle_assignment_actor(subject uuid, required_role text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_assignment_replay(actor bigint, key uuid, scope_name text, intent jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE rec fulfillment.vehicle_assignment_commands;
BEGIN
    IF key IS NULL OR key = '00000000-0000-0000-0000-000000000000'::uuid THEN
        RAISE EXCEPTION 'invalid request id' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO rec FROM fulfillment.vehicle_assignment_commands
    WHERE actor_id = actor AND request_id = key;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF rec.scope <> scope_name OR rec.command IS DISTINCT FROM intent THEN
        RAISE EXCEPTION 'request id reused with different input' USING ERRCODE = '40001';
    END IF;
    RETURN rec.result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.vehicle_assignment_replay(actor bigint, key uuid, scope_name text, intent jsonb) FROM PUBLIC;
