-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.advance_shopping_group(target bigint, reservation bigint) RETURNS bigint
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE next_revision bigint;
BEGIN
 IF NOT EXISTS (SELECT FROM fulfillment.shopping_group_items WHERE group_id=target
  AND state NOT IN ('cancelled','returned','delivered')) THEN
  PERFORM fulfillment.finish_vehicle_assignment('shopping',target,reservation,'closed');
  UPDATE fulfillment.shopping_groups SET state='closed',revision=revision+1
   WHERE id=target RETURNING revision INTO next_revision;
 ELSE
  UPDATE fulfillment.shopping_groups SET revision=revision+1 WHERE id=target RETURNING revision INTO next_revision;
 END IF;
 RETURN next_revision;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.advance_shopping_group(target bigint, reservation bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.guard_shopping_custody() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NEW.state IS NOT DISTINCT FROM OLD.state THEN RETURN NEW; END IF;
 IF NEW.state='grouped_assigned' AND NOT EXISTS (
  SELECT FROM fulfillment.shopping_group_items i JOIN fulfillment.shopping_groups g ON g.id=i.group_id
  JOIN fulfillment.vehicle_assignment_reservations v ON v.id=g.reservation_id AND v.released_at IS NULL
  WHERE i.request_id=NEW.id AND i.state='at_hub' AND g.state='accepted'
   AND v.kind='shopping' AND v.task_id=g.id AND i.request_revision+1=NEW.revision
 ) THEN RAISE EXCEPTION 'Verified group assignment required' USING ERRCODE='40001'; END IF;
 IF NEW.state='delivered' AND NOT EXISTS (
  SELECT FROM fulfillment.shopping_group_items i WHERE i.request_id=NEW.id AND i.state='delivered'
 ) THEN RAISE EXCEPTION 'Verified delivery required' USING ERRCODE='40001'; END IF;
 IF NEW.state='legacy_delivery_confirmed' AND NOT EXISTS (SELECT FROM fulfillment.shopping_legacy_custody l WHERE l.request_id=NEW.id
  AND l.old_state='delivered' AND l.resolution_kind='customer' AND l.resolved_at IS NOT NULL)
 THEN RAISE EXCEPTION 'Customer attestation required' USING ERRCODE='40001'; END IF;
 IF NEW.state='legacy_hub_unverified' AND NOT EXISTS (SELECT FROM fulfillment.shopping_legacy_custody l
  WHERE l.request_id=NEW.id AND l.resolution_kind='hub' AND l.resolved_at IS NOT NULL)
 THEN RAISE EXCEPTION 'Hub attestation required' USING ERRCODE='40001'; END IF;
 IF OLD.state IN ('grouped_assigned','group_assignment_unverified','delivery_unverified') AND NEW.state='received_hub' AND NOT EXISTS (
  SELECT FROM fulfillment.shopping_group_items i WHERE i.request_id=NEW.id AND i.state IN ('cancelled','returned')
    AND i.request_revision+2=NEW.revision
 ) AND NOT EXISTS (
  SELECT FROM fulfillment.shopping_legacy_custody l WHERE l.request_id=NEW.id AND l.resolution_kind='hub' AND l.resolved_at IS NOT NULL
 ) THEN RAISE EXCEPTION 'Physical possession required' USING ERRCODE='40001'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.guard_shopping_custody() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.record_shopping_proof_command(actor bigint, key uuid, args jsonb, result jsonb, digest text) RETURNS jsonb
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 INSERT INTO fulfillment.shopping_group_commands VALUES(actor,key,'confirm_delivery',args,result);
 INSERT INTO fulfillment.shopping_group_proof_commands VALUES(actor,key,digest);
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.record_shopping_proof_command(actor bigint, key uuid, args jsonb, result jsonb, digest text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.shopping_group_json(g fulfillment.shopping_groups) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',g.id,'captainPersonId',g.captain_person_id,'vehicleId',g.vehicle_id,
  'selectionRevision',g.selection_revision,'identityRevision',g.identity_revision,'state',g.state,'revision',g.revision,
  'items',coalesce((SELECT jsonb_agg(jsonb_build_object('requestId',i.request_id,'revision',i.revision,
    'requestRevision',r.revision,'state',i.state) ORDER BY i.request_id)
   FROM fulfillment.shopping_group_items i JOIN shopping.requests r ON r.id=i.request_id WHERE i.group_id=g.id),'[]'::jsonb));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.shopping_group_json(g fulfillment.shopping_groups) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.shopping_group_replay(actor bigint, key uuid, op text, args jsonb) RETURNS jsonb
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE prior fulfillment.shopping_group_commands;
BEGIN
 IF key IS NULL OR key='00000000-0000-0000-0000-000000000000'::uuid THEN
  RAISE EXCEPTION 'Invalid command identity' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('shopping.group:'||actor::text||':'||key::text,0));
 SELECT * INTO prior FROM fulfillment.shopping_group_commands WHERE actor_id=actor AND request_id=key;
 IF FOUND THEN
  IF (prior.operation,prior.input) IS DISTINCT FROM (op,args) THEN
   RAISE EXCEPTION 'Shopping command conflict' USING ERRCODE='40001'; END IF;
  RETURN prior.result;
 END IF;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.shopping_group_replay(actor bigint, key uuid, op text, args jsonb) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.shopping_vehicle(captain bigint) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT fulfillment.shopping_vehicle_for(captain,NULL);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.shopping_vehicle(captain bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.shopping_vehicle_for(captain bigint, own_reservation bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 PERFORM 1 FROM fulfillment.captains WHERE person_id=captain FOR SHARE;
 PERFORM 1 FROM fulfillment.captain_vehicles WHERE captain_person_id=captain FOR SHARE;
 PERFORM pg_advisory_xact_lock_shared(81312,1);
 PERFORM 1 FROM fulfillment.vehicle_service_policy_heads WHERE service='shopping' FOR SHARE;
 RETURN fulfillment.shopping_vehicle_snapshot(captain,own_reservation);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.shopping_vehicle_for(captain bigint, own_reservation bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.shopping_vehicle_snapshot(captain bigint, own_reservation bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE c fulfillment.captains; sel fulfillment.vehicle_registry_selections;
 v fulfillment.registered_vehicles; experience bigint; pol bigint;
BEGIN
 SELECT * INTO c FROM fulfillment.captains WHERE person_id=captain;
 IF NOT FOUND OR NOT c.active OR c.available_until IS NULL OR c.available_until<=clock_timestamp() THEN RETURN NULL; END IF;
 SELECT * INTO sel FROM fulfillment.vehicle_registry_selections WHERE captain_person_id=captain;
 IF NOT FOUND OR sel.vehicle_id IS NULL THEN RETURN NULL; END IF;
 SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id=sel.vehicle_id;
 IF NOT FOUND OR v.captain_person_id<>captain OR v.verification_state<>'verified' THEN RETURN NULL; END IF;
 IF EXISTS (SELECT FROM fulfillment.registered_vehicle_holds WHERE vehicle_id=v.id AND released_at IS NULL)
 OR EXISTS (SELECT FROM fulfillment.vehicle_safety_holds WHERE captain_person_id=captain AND released_at IS NULL)
 OR EXISTS (SELECT FROM fulfillment.legacy_active_task_inventory WHERE captain_person_id=captain AND resolved_at IS NULL)
 OR EXISTS (SELECT FROM fulfillment.shopping_legacy_custody WHERE person_id=captain AND old_state IN ('grouped_assigned','delivered') AND resolved_at IS NULL)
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
