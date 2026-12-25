-- +goose Up
ALTER TABLE fulfillment.shopping_group_items DROP CONSTRAINT shopping_group_items_state_check;
ALTER TABLE fulfillment.shopping_group_items ADD CONSTRAINT shopping_group_items_state_check
 CHECK (state IN ('offered','at_hub','release_pending','in_transit','return_pending','delivered','returned','cancelled'));
DROP INDEX fulfillment.shopping_group_active_request;
CREATE UNIQUE INDEX shopping_group_active_request ON fulfillment.shopping_group_items(request_id)
 WHERE state IN ('offered','at_hub','release_pending','in_transit','return_pending');
ALTER TABLE fulfillment.shopping_group_events ADD COLUMN condition_note text
 CHECK (condition_note IS NULL OR (char_length(condition_note) BETWEEN 1 AND 500 AND condition_note=btrim(condition_note)
   AND condition_note !~ '[[:cntrl:]]'));
CREATE TABLE fulfillment.shopping_group_proofs (
 group_id bigint NOT NULL, request_id bigint NOT NULL, code text UNIQUE, code_digest text NOT NULL UNIQUE,
 retry_after timestamptz, confirmed_by bigint REFERENCES identity.people(id), confirmed_key uuid,
 confirmed_at timestamptz,
 PRIMARY KEY(group_id,request_id),
 FOREIGN KEY(group_id,request_id) REFERENCES fulfillment.shopping_group_items(group_id,request_id),
 CHECK (code IS NULL OR code ~ '^[0-9A-F]{8}$'),
 CHECK ((confirmed_at IS NULL)=(confirmed_by IS NULL) AND (confirmed_at IS NULL)=(confirmed_key IS NULL)),
 CHECK (confirmed_at IS NULL OR code IS NULL)
);
REVOKE ALL ON fulfillment.shopping_group_proofs FROM PUBLIC,scope_runtime;
CREATE TABLE fulfillment.shopping_group_proof_commands (
 actor_id bigint NOT NULL, command_id uuid NOT NULL, proof_digest text NOT NULL,
 PRIMARY KEY(actor_id,command_id),
 FOREIGN KEY(actor_id,command_id) REFERENCES fulfillment.shopping_group_commands(actor_id,request_id)
);
REVOKE ALL ON fulfillment.shopping_group_proof_commands FROM PUBLIC,scope_runtime;
-- Read-only eligibility and the write path use the same policy evaluation.
-- Only the write path takes the registry and policy locks.
-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_assignment_policy_snapshot(
    service_name text,
    v fulfillment.registered_vehicles,
    ride_class text DEFAULT NULL
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    head fulfillment.vehicle_service_policy_heads;
    pol fulfillment.vehicle_service_policies;
    v_rule jsonb;
    v_doc_type text;
    v_expiry text;
    v_today date;
    v_allowed boolean;
    v_doc_ok boolean;
BEGIN
    SELECT * INTO head FROM fulfillment.vehicle_service_policy_heads
    WHERE service = service_name;
    IF NOT FOUND OR head.version = 0 THEN
        RAISE EXCEPTION 'service vehicle policy not published' USING ERRCODE = '40001';
    END IF;
    SELECT * INTO pol FROM fulfillment.vehicle_service_policies
    WHERE service = service_name AND version = head.version;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'service vehicle policy missing' USING ERRCODE = '40001';
    END IF;

    v_allowed := EXISTS (
        SELECT 1 FROM jsonb_array_elements_text(pol.policy -> 'vehicleTypes') t(val)
        WHERE t.val = v.vehicle_type
    );
    IF NOT v_allowed THEN
        RAISE EXCEPTION 'vehicle type not allowed by service policy' USING ERRCODE = '40001';
    END IF;

    IF service_name = 'ride' AND ride_class IS NOT NULL THEN
        IF NOT (pol.policy ? 'rideClasses') OR NOT ((pol.policy -> 'rideClasses') ? ride_class) THEN
            RAISE EXCEPTION 'ride class not configured in service policy' USING ERRCODE = '40001';
        END IF;
        v_allowed := EXISTS (
            SELECT 1 FROM jsonb_array_elements_text((pol.policy -> 'rideClasses') -> ride_class) t(val)
            WHERE t.val = v.vehicle_type
        );
        IF NOT v_allowed THEN
            RAISE EXCEPTION 'vehicle type not allowed for ride class' USING ERRCODE = '40001';
        END IF;
    END IF;

    v_today := (clock_timestamp() AT TIME ZONE (pol.policy ->> 'timeZone'))::date;
    FOR v_rule IN SELECT jsonb_array_elements(pol.policy -> 'documents') LOOP
        v_doc_type := v_rule ->> 'type';
        v_expiry := v_rule ->> 'expiry';
        -- Only the latest logical document can establish eligibility.
        SELECT EXISTS (
            SELECT 1 FROM (
                SELECT d.* FROM fulfillment.assignment_documents d
                WHERE d.captain_person_id = v.captain_person_id AND d.doc_type = v_doc_type
                  AND ((v_doc_type = 'driver_license' AND d.vehicle_id IS NULL)
                    OR (v_doc_type <> 'driver_license' AND d.vehicle_id = v.id))
                ORDER BY d.id DESC LIMIT 1
            ) d
            WHERE d.state = 'verified'
              AND (v_doc_type = 'driver_license' OR d.identity_revision = v.identity_revision)
              AND (
                  v_expiry = 'ignore'
                  OR (v_expiry = 'inclusive' AND d.expires_on IS NOT NULL AND d.expires_on >= v_today)
                  OR (v_expiry = 'exclusive' AND d.expires_on IS NOT NULL AND d.expires_on > v_today)
              )
        ) INTO v_doc_ok;
        IF NOT v_doc_ok THEN
            RAISE EXCEPTION 'required vehicle document missing or expired' USING ERRCODE = '40001';
        END IF;
    END LOOP;
    RETURN pol.version;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.check_vehicle_assignment_policy(
 service_name text,v fulfillment.registered_vehicles,ride_class text DEFAULT NULL)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 PERFORM pg_advisory_xact_lock_shared(81312,1);
 PERFORM 1 FROM fulfillment.vehicle_service_policy_heads WHERE service=service_name FOR SHARE;
 RETURN fulfillment.vehicle_assignment_policy_snapshot(service_name,v,ride_class);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION fulfillment.shopping_vehicle_snapshot(captain bigint, own_reservation bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.guard_shopping_custody()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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

-- +goose StatementBegin
CREATE FUNCTION fulfillment.shopping_vehicle_for(captain bigint,own_reservation bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 PERFORM 1 FROM fulfillment.captains WHERE person_id=captain FOR SHARE;
 PERFORM 1 FROM fulfillment.captain_vehicles WHERE captain_person_id=captain FOR SHARE;
 PERFORM pg_advisory_xact_lock_shared(81312,1);
 PERFORM 1 FROM fulfillment.vehicle_service_policy_heads WHERE service='shopping' FOR SHARE;
 RETURN fulfillment.shopping_vehicle_snapshot(captain,own_reservation);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.shopping_vehicle(captain bigint)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT fulfillment.shopping_vehicle_for(captain,NULL);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION shopping.list_group_candidates(subject uuid,before_id bigint DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE candidate record; result jsonb:='[]'; v jsonb; last_id bigint; n int:=0; gate boolean;
BEGIN
 SELECT active INTO gate FROM fulfillment.vehicle_assignment_activation WHERE id=1;
 PERFORM shopping.lock_group_actor(subject,'group_assign');
 IF NOT gate THEN RAISE EXCEPTION 'Vehicle assignment is inactive' USING ERRCODE='40001'; END IF;
 IF before_id IS NOT NULL AND before_id<1 THEN RAISE EXCEPTION 'Invalid cursor' USING ERRCODE='22023'; END IF;
 FOR candidate IN SELECT c.person_id FROM fulfillment.captains c
  JOIN fulfillment.vehicle_registry_selections s ON s.captain_person_id=c.person_id AND s.vehicle_id IS NOT NULL
  JOIN fulfillment.registered_vehicles v ON v.id=s.vehicle_id AND v.verification_state='verified'
  WHERE c.active AND c.available_until>clock_timestamp() AND (before_id IS NULL OR c.person_id<before_id)
   AND EXISTS (SELECT FROM fulfillment.deliveries d WHERE d.captain_id=c.person_id AND d.stage='delivered')
  ORDER BY c.person_id DESC LOOP
  v:=fulfillment.shopping_vehicle_snapshot(candidate.person_id,NULL);
  IF v IS NULL THEN CONTINUE; END IF;
  IF n=50 THEN RETURN jsonb_build_object('items',result,'next',last_id); END IF;
  result:=result||jsonb_build_array(v); last_id:=candidate.person_id; n:=n+1;
 END LOOP;
 RETURN jsonb_build_object('items',result,'next',NULL);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.advance_shopping_group(target bigint, reservation bigint)
RETURNS bigint LANGUAGE plpgsql SET search_path=pg_catalog AS $$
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

-- +goose StatementBegin
CREATE FUNCTION shopping.act_group_item(subject uuid,key uuid,target bigint,request bigint,
 expected_group bigint,expected_item bigint,action text,note text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; args jsonb; prior jsonb; result jsonb; g fulfillment.shopping_groups;
 i fulfillment.shopping_group_items; req shopping.requests; gate boolean; v jsonb;
 clean text:=nullif(btrim(note),''); token text; next_revision bigint;
BEGIN
 SELECT active INTO gate FROM fulfillment.vehicle_assignment_activation WHERE id=1 FOR SHARE;
 IF action IN ('release','receive_return') THEN actor:=shopping.lock_hub_actor(subject);
 ELSIF action IN ('acknowledge','return') THEN
  actor:=fulfillment.vehicle_registry_captain(subject,action='acknowledge');
  IF actor IS NULL THEN RAISE EXCEPTION 'Captain access denied' USING ERRCODE='42501'; END IF;
 ELSE RAISE EXCEPTION 'Invalid custody action' USING ERRCODE='22023'; END IF;
 IF target IS NULL OR target<1 OR request IS NULL OR request<1 OR expected_group IS NULL OR expected_group<1
 OR expected_item IS NULL OR expected_item<1 OR
 (action IN ('release','receive_return') AND (clean IS NULL OR char_length(clean)>500 OR clean ~ '[[:cntrl:]]'))
 OR (action IN ('acknowledge','return') AND clean IS NOT NULL) THEN
  RAISE EXCEPTION 'Invalid custody input' USING ERRCODE='22023'; END IF;
 args:=jsonb_build_array(target,request,expected_group,expected_item,clean);
 prior:=fulfillment.shopping_group_replay(actor,key,action,args);
 IF prior IS NOT NULL THEN RETURN prior; END IF;
 SELECT * INTO g FROM fulfillment.shopping_groups WHERE id=target FOR UPDATE;
 IF NOT FOUND OR (action IN ('acknowledge','return') AND g.captain_person_id<>actor) THEN RETURN NULL; END IF;
 SELECT * INTO i FROM fulfillment.shopping_group_items WHERE group_id=target AND request_id=request FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO req FROM shopping.requests WHERE id=request FOR UPDATE;
 IF g.state<>'accepted' OR g.revision<>expected_group OR i.revision<>expected_item OR req.state<>'grouped_assigned' THEN
  RAISE EXCEPTION 'Group item changed' USING ERRCODE='40001'; END IF;
 IF action='release' THEN
  IF i.state<>'at_hub' OR NOT gate THEN RAISE EXCEPTION 'Release unavailable' USING ERRCODE='40001'; END IF;
  v:=fulfillment.shopping_vehicle_for(g.captain_person_id,g.reservation_id);
  IF v IS NULL OR (v->>'vehicleId')::bigint<>g.vehicle_id OR (v->>'selectionRevision')::bigint<>g.selection_revision
   OR (v->>'identityRevision')::bigint<>g.identity_revision THEN
   RAISE EXCEPTION 'Captain or vehicle no longer eligible' USING ERRCODE='40001'; END IF;
  PERFORM shopping.require_active_destination(request);
  UPDATE fulfillment.shopping_group_items SET state='release_pending',revision=revision+1
   WHERE group_id=target AND request_id=request;
 ELSIF action='acknowledge' THEN
  IF i.state<>'release_pending' THEN RAISE EXCEPTION 'Receipt unavailable' USING ERRCODE='40001'; END IF;
  LOOP
   token:=upper(substr(replace(gen_random_uuid()::text,'-',''),1,8));
   BEGIN
    INSERT INTO fulfillment.shopping_group_proofs(group_id,request_id,code,code_digest)
     VALUES(target,request,token,encode(sha256(convert_to(token,'UTF8')),'hex'));
    EXIT;
   EXCEPTION WHEN unique_violation THEN NULL; END;
  END LOOP;
  UPDATE fulfillment.shopping_group_items SET state='in_transit',revision=revision+1
   WHERE group_id=target AND request_id=request;
 ELSIF action='return' THEN
  IF i.state<>'in_transit' THEN RAISE EXCEPTION 'Return unavailable' USING ERRCODE='40001'; END IF;
  UPDATE fulfillment.shopping_group_items SET state='return_pending',revision=revision+1
   WHERE group_id=target AND request_id=request;
 ELSE
  IF i.state NOT IN ('release_pending','in_transit','return_pending') THEN
   RAISE EXCEPTION 'Return receipt unavailable' USING ERRCODE='40001'; END IF;
  UPDATE fulfillment.shopping_group_proofs SET code=NULL WHERE group_id=target AND request_id=request;
  UPDATE fulfillment.shopping_group_items SET state='returned',revision=revision+1
   WHERE group_id=target AND request_id=request;
  UPDATE shopping.requests SET state='received_hub',revision=revision+1,updated_at=clock_timestamp() WHERE id=request;
 END IF;
 next_revision:=fulfillment.advance_shopping_group(target,g.reservation_id);
 INSERT INTO fulfillment.shopping_group_events(group_id,request_id,actor_id,action,condition_note)
  VALUES(target,request,actor,action,clean);
 result:=jsonb_build_object('id',target,'revision',next_revision);
 INSERT INTO fulfillment.shopping_group_commands VALUES(actor,key,action,args,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.record_shopping_proof_command(actor bigint,key uuid,args jsonb,result jsonb,digest text)
RETURNS jsonb LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
 INSERT INTO fulfillment.shopping_group_commands VALUES(actor,key,'confirm_delivery',args,result);
 INSERT INTO fulfillment.shopping_group_proof_commands VALUES(actor,key,digest);
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION shopping.confirm_group_delivery(subject uuid,key uuid,target bigint,request bigint,
 expected_item bigint,proof text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; args jsonb; prior jsonb; result jsonb; g fulfillment.shopping_groups;
 i fulfillment.shopping_group_items; req shopping.requests; p fulfillment.shopping_group_proofs;
 next_revision bigint; wait_seconds integer; digest text;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Customer access denied' USING ERRCODE='42501'; END IF;
 IF target IS NULL OR target<1 OR request IS NULL OR request<1 OR expected_item IS NULL OR expected_item<1
 OR proof IS NULL OR proof !~ '^[0-9A-F]{8}$' THEN
  RAISE EXCEPTION 'Invalid delivery confirmation' USING ERRCODE='22023'; END IF;
 digest:=encode(sha256(convert_to(proof,'UTF8')),'hex');
 args:=jsonb_build_array(target,request,expected_item);
 prior:=fulfillment.shopping_group_replay(actor,key,'confirm_delivery',args);
 IF prior IS NOT NULL THEN
  IF NOT EXISTS (SELECT FROM fulfillment.shopping_group_proof_commands
   WHERE actor_id=actor AND command_id=key AND proof_digest=digest) THEN
   RAISE EXCEPTION 'Shopping command conflict' USING ERRCODE='40001'; END IF;
  RETURN prior;
 END IF;
 SELECT * INTO g FROM fulfillment.shopping_groups WHERE id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO i FROM fulfillment.shopping_group_items WHERE group_id=target AND request_id=request FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO req FROM shopping.requests WHERE id=request FOR UPDATE;
 IF NOT FOUND OR req.customer_person_id<>actor THEN RETURN NULL; END IF;
 IF g.state<>'accepted' OR i.state<>'in_transit' OR i.revision<>expected_item OR req.state<>'grouped_assigned' THEN
  RAISE EXCEPTION 'Delivery changed' USING ERRCODE='40001'; END IF;
 SELECT * INTO p FROM fulfillment.shopping_group_proofs WHERE group_id=target AND request_id=request FOR UPDATE;
 IF NOT FOUND OR p.code IS NULL THEN RAISE EXCEPTION 'Delivery proof unavailable' USING ERRCODE='40001'; END IF;
 IF p.retry_after>clock_timestamp() THEN
  wait_seconds:=greatest(1,ceil(extract(epoch FROM p.retry_after-clock_timestamp()))::integer);
  result:=jsonb_build_object('proofRejected',true,'retryAfterSeconds',wait_seconds);
  RETURN fulfillment.record_shopping_proof_command(actor,key,args,result,digest);
 END IF;
 IF p.code IS DISTINCT FROM proof THEN
  UPDATE fulfillment.shopping_group_proofs SET retry_after=clock_timestamp()+interval '3 seconds'
   WHERE group_id=target AND request_id=request;
  result:=jsonb_build_object('proofRejected',true,'retryAfterSeconds',3);
  RETURN fulfillment.record_shopping_proof_command(actor,key,args,result,digest);
 END IF;
 UPDATE fulfillment.shopping_group_proofs SET code=NULL,retry_after=NULL,confirmed_by=actor,confirmed_key=key,
  confirmed_at=clock_timestamp() WHERE group_id=target AND request_id=request;
 UPDATE fulfillment.shopping_group_items SET state='delivered',revision=revision+1
  WHERE group_id=target AND request_id=request;
 UPDATE shopping.requests SET state='delivered',revision=revision+1,updated_at=clock_timestamp() WHERE id=request;
 next_revision:=fulfillment.advance_shopping_group(target,g.reservation_id);
 INSERT INTO fulfillment.shopping_group_events(group_id,request_id,actor_id,action)
  VALUES(target,request,actor,'confirm_delivery');
 result:=jsonb_build_object('id',target,'revision',next_revision);
 RETURN fulfillment.record_shopping_proof_command(actor,key,args,result,digest);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION shopping.captain_group_item_details(subject uuid,target bigint,request bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; g fulfillment.shopping_groups; d shopping.delivery_destinations;
 p fulfillment.shopping_group_proofs; gate boolean;
BEGIN
 SELECT active INTO gate FROM fulfillment.vehicle_assignment_activation WHERE id=1 FOR SHARE;
 actor:=fulfillment.vehicle_registry_captain(subject,true);
 IF actor IS NULL THEN RAISE EXCEPTION 'Captain access denied' USING ERRCODE='42501'; END IF;
 SELECT * INTO g FROM fulfillment.shopping_groups WHERE id=target AND captain_person_id=actor AND state='accepted' FOR SHARE;
 IF NOT FOUND OR NOT EXISTS (SELECT FROM fulfillment.shopping_group_items
  WHERE group_id=target AND request_id=request AND state='in_transit') THEN RETURN NULL; END IF;
 IF NOT gate OR fulfillment.shopping_vehicle_for(actor,g.reservation_id) IS NULL THEN
  RAISE EXCEPTION 'Captain or vehicle no longer eligible' USING ERRCODE='40001'; END IF;
 PERFORM shopping.require_active_destination(request);
 SELECT * INTO d FROM shopping.delivery_destinations WHERE request_id=request;
 SELECT * INTO p FROM fulfillment.shopping_group_proofs WHERE group_id=target AND request_id=request;
 IF NOT FOUND OR p.code IS NULL THEN RETURN NULL; END IF;
 RETURN jsonb_build_object('requestId',request,'recipientName',d.recipient_name,'address',d.address,
  'serviceArea',d.service_area_name,'city',d.city_name,'latitude',d.latitude,'longitude',d.longitude,'proof',p.code);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION shopping.customer_group_deliveries(subject uuid,before_id bigint DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; result jsonb; next_id bigint;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Customer access denied' USING ERRCODE='42501'; END IF;
 IF before_id IS NOT NULL AND before_id<1 THEN RAISE EXCEPTION 'Invalid cursor' USING ERRCODE='22023'; END IF;
 WITH page AS (
  SELECT i.*,row_number() OVER (ORDER BY i.request_id DESC) n
  FROM fulfillment.shopping_group_items i JOIN shopping.requests r ON r.id=i.request_id
  WHERE r.customer_person_id=actor AND i.state IN ('in_transit','return_pending')
   AND (before_id IS NULL OR i.request_id<before_id)
  ORDER BY i.request_id DESC LIMIT 51
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object('groupId',group_id,'requestId',request_id,
   'revision',revision,'state',state) ORDER BY request_id DESC) FILTER (WHERE n<=50),'[]'::jsonb),
  CASE WHEN count(*)>50 THEN min(request_id) FILTER (WHERE n<=50) END
 INTO result,next_id FROM page;
 RETURN jsonb_build_object('items',result,'next',next_id);
END;
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION fulfillment.vehicle_assignment_policy_snapshot(text,fulfillment.registered_vehicles,text),
 fulfillment.shopping_vehicle_snapshot(bigint,bigint),fulfillment.shopping_vehicle_for(bigint,bigint),fulfillment.advance_shopping_group(bigint,bigint),
 fulfillment.record_shopping_proof_command(bigint,uuid,jsonb,jsonb,text)
 FROM PUBLIC,scope_runtime;
REVOKE ALL ON FUNCTION shopping.act_group_item(uuid,uuid,bigint,bigint,bigint,bigint,text,text),
 shopping.confirm_group_delivery(uuid,uuid,bigint,bigint,bigint,text),
 shopping.captain_group_item_details(uuid,bigint,bigint),shopping.customer_group_deliveries(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION shopping.act_group_item(uuid,uuid,bigint,bigint,bigint,bigint,text,text),
 shopping.confirm_group_delivery(uuid,uuid,bigint,bigint,bigint,text),
 shopping.captain_group_item_details(uuid,bigint,bigint),shopping.customer_group_deliveries(uuid,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.list_group_ready_requests(subject uuid,before_id bigint DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb; next_id bigint;
BEGIN
 PERFORM shopping.lock_group_actor(subject,'group_assign');
 IF before_id IS NOT NULL AND before_id<1 THEN RAISE EXCEPTION 'Invalid cursor' USING ERRCODE='22023'; END IF;
 WITH page AS (
  SELECT r.id,r.revision,r.product_url,r.options_text,r.quantity,d.service_area_name,
   row_number() OVER (ORDER BY r.id DESC) n
  FROM shopping.requests r JOIN shopping.delivery_destinations d ON d.request_id=r.id
  JOIN geography.service_areas a ON a.id=d.service_area_id AND a.city_id=d.city_id AND a.active
  JOIN geography.cities c ON c.id=d.city_id AND c.active
  JOIN shopping.hub_receipts h ON h.request_id=r.id
  JOIN shopping.confirmed_hub_purchases p ON p.id=h.purchase_attempt_id AND p.request_id=r.id
  WHERE r.state='received_hub' AND (before_id IS NULL OR r.id<before_id)
   AND NOT EXISTS (SELECT FROM fulfillment.shopping_group_items i WHERE i.request_id=r.id
    AND i.state IN ('offered','at_hub','release_pending','in_transit','return_pending'))
  ORDER BY r.id DESC LIMIT 51
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'revision',revision,'productUrl',product_url,
  'optionsText',options_text,'quantity',quantity,'serviceArea',service_area_name) ORDER BY id DESC)
  FILTER (WHERE n<=50),'[]'::jsonb), CASE WHEN count(*)>50 THEN min(id) FILTER (WHERE n<=50) END
 INTO result,next_id FROM page;
 RETURN jsonb_build_object('items',result,'next',next_id);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.list_group_ready_requests(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION shopping.list_group_ready_requests(uuid,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.list_group_hub_items(subject uuid,before_id bigint DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb; next_id bigint;
BEGIN
 PERFORM shopping.lock_hub_actor(subject);
 IF before_id IS NOT NULL AND before_id<1 THEN RAISE EXCEPTION 'Invalid cursor' USING ERRCODE='22023'; END IF;
 WITH page AS (
  SELECT i.request_id,i.revision item_revision,i.state,g.id group_id,g.revision group_revision,
   g.captain_person_id,r.product_url,r.quantity,r.purchase_ref,
   row_number() OVER (ORDER BY i.request_id DESC) n
  FROM fulfillment.shopping_group_items i JOIN fulfillment.shopping_groups g ON g.id=i.group_id
  JOIN shopping.requests r ON r.id=i.request_id
  WHERE g.state='accepted' AND i.state IN ('at_hub','release_pending','in_transit','return_pending')
   AND (before_id IS NULL OR i.request_id<before_id)
  ORDER BY i.request_id DESC LIMIT 51
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object('groupId',group_id,'groupRevision',group_revision,
   'requestId',request_id,'itemRevision',item_revision,'state',state,'captainPersonId',captain_person_id,
   'productUrl',product_url,'quantity',quantity,'purchaseRef',purchase_ref) ORDER BY request_id DESC)
   FILTER (WHERE n<=50),'[]'::jsonb), CASE WHEN count(*)>50 THEN min(request_id) FILTER (WHERE n<=50) END
 INTO result,next_id FROM page;
 RETURN jsonb_build_object('items',result,'next',next_id);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.list_group_hub_items(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION shopping.list_group_hub_items(uuid,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.confirm_legacy_delivery(subject uuid,key uuid,target bigint,expected bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; args jsonb; prior jsonb; result jsonb; req shopping.requests; legacy fulfillment.shopping_legacy_custody;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Customer access denied' USING ERRCODE='42501'; END IF;
 IF target IS NULL OR target<1 OR expected IS NULL OR expected<1 THEN
  RAISE EXCEPTION 'Invalid legacy confirmation' USING ERRCODE='22023'; END IF;
 args:=jsonb_build_array(target,expected);
 prior:=fulfillment.shopping_group_replay(actor,key,'confirm_legacy',args);
 IF prior IS NOT NULL THEN RETURN prior; END IF;
 SELECT * INTO req FROM shopping.requests WHERE id=target AND customer_person_id=actor FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO legacy FROM fulfillment.shopping_legacy_custody WHERE request_id=target FOR UPDATE;
 IF NOT FOUND OR legacy.old_state<>'delivered' OR legacy.resolved_at IS NOT NULL
  OR req.state<>'delivery_unverified' OR req.revision<>expected THEN
  RAISE EXCEPTION 'Legacy delivery changed' USING ERRCODE='40001'; END IF;
 UPDATE fulfillment.shopping_legacy_custody SET resolved_by=actor,resolution_note='Customer confirmed receipt',
  resolution_kind='customer',resolved_at=clock_timestamp() WHERE request_id=target;
 UPDATE shopping.requests SET state='legacy_delivery_confirmed',revision=revision+1,updated_at=clock_timestamp() WHERE id=target;
 result:=jsonb_build_object('id',target,'revision',expected+1);
 INSERT INTO fulfillment.shopping_group_commands VALUES(actor,key,'confirm_legacy',args,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.confirm_legacy_delivery(uuid,uuid,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION shopping.confirm_legacy_delivery(uuid,uuid,bigint,bigint) TO scope_runtime;

-- The older hub projection includes every historical receipt. Keep unverified
-- records out of its actionable queue; their evidence is in the legacy archive.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION shopping.list_hub_requests(subject uuid,before_id bigint DEFAULT NULL)
RETURNS SETOF shopping.hub_request_projection LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT shopping.has_grant(subject,'hub_receive') THEN
  RAISE EXCEPTION 'Shopping hub access denied' USING ERRCODE='42501'; END IF;
 RETURN QUERY SELECT p.* FROM shopping.hub_request_projection p
 WHERE p.state IN ('purchased','received_hub','grouped_assigned','delivered')
  AND (p.state='purchased' OR p.received_at IS NOT NULL) AND (before_id IS NULL OR p.id<before_id)
 ORDER BY p.id DESC LIMIT 50;
END;
$$;
-- +goose StatementEnd
