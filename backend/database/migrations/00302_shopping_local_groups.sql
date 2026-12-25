-- +goose Up
-- One vehicle reservation per group; each request retains its own custody.
CREATE TABLE fulfillment.shopping_groups (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    captain_person_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
    vehicle_id bigint NOT NULL REFERENCES fulfillment.registered_vehicles(id),
    selection_revision bigint NOT NULL CHECK (selection_revision>0),
    identity_revision bigint NOT NULL CHECK (identity_revision>0),
    selected_by bigint NOT NULL REFERENCES identity.people(id),
    state text NOT NULL DEFAULT 'offered' CHECK (state IN ('offered','accepted','closed','cancelled','declined')),
    revision bigint NOT NULL DEFAULT 1 CHECK (revision>0),
    reservation_id bigint UNIQUE REFERENCES fulfillment.vehicle_assignment_reservations(id),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    CHECK ((state IN ('accepted','closed')) = (reservation_id IS NOT NULL))
);
CREATE TABLE fulfillment.shopping_group_items (
    group_id bigint NOT NULL REFERENCES fulfillment.shopping_groups(id),
    request_id bigint NOT NULL REFERENCES shopping.requests(id),
    request_revision bigint NOT NULL CHECK (request_revision>0),
    revision bigint NOT NULL DEFAULT 1 CHECK (revision>0),
    state text NOT NULL DEFAULT 'offered' CHECK (state IN ('offered','at_hub','cancelled')),
    PRIMARY KEY (group_id,request_id)
);
CREATE UNIQUE INDEX shopping_group_active_request ON fulfillment.shopping_group_items(request_id)
    WHERE state IN ('offered','at_hub');
CREATE TABLE fulfillment.shopping_group_commands (
    actor_id bigint NOT NULL REFERENCES identity.people(id),
    request_id uuid NOT NULL CHECK (request_id<>'00000000-0000-0000-0000-000000000000'::uuid),
    operation text NOT NULL,
    input jsonb NOT NULL,
    result jsonb NOT NULL,
    PRIMARY KEY (actor_id,request_id)
);
CREATE TABLE fulfillment.shopping_group_events (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    group_id bigint NOT NULL REFERENCES fulfillment.shopping_groups(id),
    request_id bigint REFERENCES shopping.requests(id),
    actor_id bigint NOT NULL REFERENCES identity.people(id),
    action text NOT NULL,
    recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
-- Preserve the original values before removing the unverified legacy writer.
CREATE TABLE fulfillment.shopping_legacy_custody (
    request_id bigint PRIMARY KEY REFERENCES shopping.requests(id),
    old_group text,
    person_id bigint REFERENCES identity.people(id),
    old_state text NOT NULL CHECK (old_state IN ('grouped_assigned','delivered')),
    old_revision bigint NOT NULL CHECK (old_revision>0),
    recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    resolved_by bigint REFERENCES identity.people(id),
    resolution_note text,
    resolution_kind text CHECK (resolution_kind IN ('hub','customer')),
    resolved_at timestamptz,
    CHECK ((resolved_at IS NULL)=(resolved_by IS NULL) AND (resolved_at IS NULL)=(resolution_note IS NULL)
      AND (resolved_at IS NULL)=(resolution_kind IS NULL))
);
-- A new physical attestation may bind an old, unbound receipt to a verified
-- purchase. Preserve the complete prior receipt before changing its binding.
CREATE TABLE shopping.legacy_hub_attestations (
 request_id bigint PRIMARY KEY REFERENCES shopping.requests(id),
 purchase_attempt_id bigint NOT NULL REFERENCES shopping.purchase_attempts(id),
 hub_receipt_id bigint NOT NULL REFERENCES shopping.hub_receipts(id),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 condition_note text NOT NULL,
 previous_receipt jsonb,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
REVOKE ALL ON shopping.legacy_hub_attestations FROM PUBLIC,scope_runtime;
INSERT INTO fulfillment.shopping_legacy_custody(request_id,old_group,person_id,old_state,old_revision)
 SELECT id,local_group_id,assigned_captain_person_id,state,revision FROM shopping.requests
 WHERE state IN ('grouped_assigned','delivered');
DROP FUNCTION shopping.assign_local_group(uuid,bigint,bigint,text,bigint);
ALTER TABLE shopping.requests DROP CONSTRAINT requests_state_check;
ALTER TABLE shopping.requests ADD CONSTRAINT requests_state_check CHECK (state IN (
 'draft','quoted','accepted','purchasing','purchase_unknown','purchased','received_hub',
 'grouped_assigned','delivered','group_assignment_unverified','delivery_unverified','legacy_delivery_confirmed','legacy_hub_unverified','cancelled'));
UPDATE shopping.requests SET state=CASE WHEN state='delivered' THEN 'delivery_unverified' ELSE 'group_assignment_unverified' END,
 revision=revision+1,updated_at=clock_timestamp() WHERE state IN ('grouped_assigned','delivered');
ALTER TABLE shopping.requests DROP COLUMN local_group_id, DROP COLUMN assigned_captain_person_id;
REVOKE ALL ON fulfillment.shopping_groups,fulfillment.shopping_group_items,
 fulfillment.shopping_group_commands,fulfillment.shopping_group_events,fulfillment.shopping_legacy_custody
 FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.lock_group_actor(subject uuid, capability text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint;
BEGIN
 SELECT l.person_id INTO actor FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
 JOIN shopping.grants g ON g.person_id=l.person_id AND g.capability=lock_group_actor.capability AND g.revoked_at IS NULL
 WHERE l.provider_subject=subject FOR SHARE OF l,o,g;
 IF NOT FOUND THEN RAISE EXCEPTION 'Shopping access denied' USING ERRCODE='42501'; END IF;
 RETURN actor;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.guard_shopping_custody()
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
  SELECT FROM fulfillment.shopping_group_items i WHERE i.request_id=NEW.id AND i.state='cancelled'
    AND i.request_revision+2=NEW.revision
 ) AND NOT EXISTS (
  SELECT FROM fulfillment.shopping_legacy_custody l WHERE l.request_id=NEW.id AND l.resolution_kind='hub' AND l.resolved_at IS NOT NULL
 ) THEN RAISE EXCEPTION 'Physical possession required' USING ERRCODE='40001'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
CREATE TRIGGER guard_shopping_custody BEFORE UPDATE OF state ON shopping.requests
 FOR EACH ROW EXECUTE FUNCTION fulfillment.guard_shopping_custody();
-- +goose StatementBegin
CREATE FUNCTION fulfillment.shopping_group_replay(actor bigint,key uuid,op text,args jsonb)
RETURNS jsonb LANGUAGE plpgsql SET search_path=pg_catalog AS $$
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
-- +goose StatementBegin
CREATE FUNCTION fulfillment.shopping_vehicle(captain bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE c fulfillment.captains; sel fulfillment.vehicle_registry_selections;
 v fulfillment.registered_vehicles; experience bigint; pol bigint;
BEGIN
 SELECT * INTO c FROM fulfillment.captains WHERE person_id=captain FOR SHARE;
 IF NOT FOUND OR NOT c.active OR c.available_until IS NULL OR c.available_until<=clock_timestamp() THEN RETURN NULL; END IF;
 PERFORM 1 FROM fulfillment.captain_vehicles WHERE captain_person_id=captain FOR SHARE;
 PERFORM pg_advisory_xact_lock_shared(81312,1);
 SELECT * INTO sel FROM fulfillment.vehicle_registry_selections WHERE captain_person_id=captain;
 IF NOT FOUND OR sel.vehicle_id IS NULL THEN RETURN NULL; END IF;
 SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id=sel.vehicle_id;
 IF NOT FOUND OR v.captain_person_id<>captain OR v.verification_state<>'verified' THEN RETURN NULL; END IF;
 IF EXISTS (SELECT FROM fulfillment.registered_vehicle_holds WHERE vehicle_id=v.id AND released_at IS NULL)
 OR EXISTS (SELECT FROM fulfillment.vehicle_safety_holds WHERE captain_person_id=captain AND released_at IS NULL)
 OR EXISTS (SELECT FROM fulfillment.legacy_active_task_inventory WHERE captain_person_id=captain AND resolved_at IS NULL)
 OR EXISTS (SELECT FROM fulfillment.shopping_legacy_custody WHERE person_id=captain AND old_state IN ('grouped_assigned','delivered') AND resolved_at IS NULL)
 OR EXISTS (SELECT FROM fulfillment.vehicle_assignment_reservations WHERE captain_person_id=captain AND released_at IS NULL)
 THEN RETURN NULL; END IF;
 SELECT count(*) INTO experience FROM fulfillment.deliveries WHERE captain_id=captain AND stage='delivered';
 IF experience=0 THEN RETURN NULL; END IF;
 BEGIN
  pol:=fulfillment.check_vehicle_assignment_policy('shopping',v);
 EXCEPTION WHEN serialization_failure THEN RETURN NULL; END;
 RETURN jsonb_build_object('captainPersonId',captain,'vehicleId',v.id,'vehicleType',v.vehicle_type,
  'selectionRevision',sel.revision,'identityRevision',v.identity_revision,'completedStoreMissions',experience);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION shopping.list_group_candidates(subject uuid,before_id bigint DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE candidate record; result jsonb:='[]'; v jsonb; last_id bigint; n int:=0; gate boolean;
BEGIN
 SELECT active INTO gate FROM fulfillment.vehicle_assignment_activation WHERE id=1 FOR SHARE;
 PERFORM shopping.lock_group_actor(subject,'group_assign');
 IF NOT gate THEN RAISE EXCEPTION 'Vehicle assignment is inactive' USING ERRCODE='40001'; END IF;
 IF before_id IS NOT NULL AND before_id<1 THEN RAISE EXCEPTION 'Invalid cursor' USING ERRCODE='22023'; END IF;
 FOR candidate IN SELECT person_id FROM fulfillment.captains
  WHERE active AND available_until>clock_timestamp() AND (before_id IS NULL OR person_id<before_id)
  ORDER BY person_id DESC LOOP
  v:=fulfillment.shopping_vehicle(candidate.person_id);
  IF v IS NULL THEN CONTINUE; END IF;
  IF n=50 THEN RETURN jsonb_build_object('items',result,'next',last_id); END IF;
  result:=result||jsonb_build_array(v); last_id:=candidate.person_id; n:=n+1;
 END LOOP;
 RETURN jsonb_build_object('items',result,'next',NULL);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION shopping.create_group(subject uuid,key uuid,captain bigint,vehicle bigint,
 selection_rev bigint,identity_rev bigint,requests jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; args jsonb; prior jsonb; result jsonb; v jsonb; g bigint; item jsonb;
 req shopping.requests; last_id bigint:=0; rid bigint; rev bigint; gate boolean;
BEGIN
 SELECT active INTO gate FROM fulfillment.vehicle_assignment_activation WHERE id=1 FOR SHARE;
 actor:=shopping.lock_group_actor(subject,'group_assign');
 IF captain IS NULL OR captain<1 OR vehicle IS NULL OR vehicle<1 OR selection_rev IS NULL OR selection_rev<1
 OR identity_rev IS NULL OR identity_rev<1 OR requests IS NULL OR jsonb_typeof(requests)<>'array'
 OR jsonb_array_length(requests) NOT BETWEEN 1 AND 20 THEN
  RAISE EXCEPTION 'Invalid group input' USING ERRCODE='22023'; END IF;
 args:=jsonb_build_array(captain,vehicle,selection_rev,identity_rev,requests);
 prior:=fulfillment.shopping_group_replay(actor,key,'create',args);
 IF prior IS NOT NULL THEN RETURN prior; END IF;
 IF NOT gate THEN RAISE EXCEPTION 'Vehicle assignment is inactive' USING ERRCODE='40001'; END IF;
 FOR item IN SELECT jsonb_array_elements(requests) LOOP
  IF jsonb_typeof(item)<>'object' OR jsonb_typeof(item->'id') IS DISTINCT FROM 'number'
  OR jsonb_typeof(item->'revision') IS DISTINCT FROM 'number'
  OR (item->>'id') !~ '^[1-9][0-9]{0,15}$' OR (item->>'revision') !~ '^[1-9][0-9]{0,15}$'
  OR EXISTS (SELECT FROM jsonb_object_keys(item) k WHERE k NOT IN ('id','revision')) THEN
   RAISE EXCEPTION 'Invalid request binding' USING ERRCODE='22023'; END IF;
  rid:=(item->>'id')::bigint; rev:=(item->>'revision')::bigint;
  IF rid<=last_id OR rid>9007199254740991 OR rev>9007199254740991 THEN
   RAISE EXCEPTION 'Requests must be unique and ordered' USING ERRCODE='22023'; END IF;
  last_id:=rid;
  SELECT * INTO req FROM shopping.requests WHERE id=rid FOR UPDATE;
  IF NOT FOUND OR req.state<>'received_hub' OR req.revision<>rev OR req.customer_person_id=captain
   OR NOT EXISTS (SELECT FROM shopping.hub_receipts h JOIN shopping.confirmed_hub_purchases p
      ON p.id=h.purchase_attempt_id AND p.request_id=h.request_id WHERE h.request_id=rid)
   OR EXISTS (SELECT FROM fulfillment.shopping_group_items i WHERE i.request_id=rid AND i.state IN ('offered','at_hub','release_pending','in_transit','return_pending')) THEN
   RAISE EXCEPTION 'Request not ready for grouping' USING ERRCODE='40001'; END IF;
  PERFORM shopping.require_active_destination(rid);
 END LOOP;
 v:=fulfillment.shopping_vehicle(captain);
 IF v IS NULL OR (v->>'vehicleId')::bigint<>vehicle OR (v->>'selectionRevision')::bigint<>selection_rev
 OR (v->>'identityRevision')::bigint<>identity_rev THEN
  RAISE EXCEPTION 'Captain or vehicle is no longer eligible' USING ERRCODE='40001'; END IF;
 INSERT INTO fulfillment.shopping_groups(captain_person_id,vehicle_id,selection_revision,identity_revision,selected_by)
  VALUES(captain,vehicle,selection_rev,identity_rev,actor) RETURNING id INTO g;
 INSERT INTO fulfillment.shopping_group_items(group_id,request_id,request_revision)
  SELECT g,(x->>'id')::bigint,(x->>'revision')::bigint FROM jsonb_array_elements(requests) x;
 INSERT INTO fulfillment.shopping_group_events(group_id,actor_id,action) VALUES(g,actor,'offered');
 result:=jsonb_build_object('id',g,'revision',1);
 INSERT INTO fulfillment.shopping_group_commands VALUES(actor,key,'create',args,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION shopping.respond_group(subject uuid,key uuid,target bigint,expected bigint,action text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; args jsonb; prior jsonb; result jsonb; g fulfillment.shopping_groups;
 req shopping.requests; item fulfillment.shopping_group_items; gate boolean; v jsonb; res jsonb;
BEGIN
 SELECT active INTO gate FROM fulfillment.vehicle_assignment_activation WHERE id=1 FOR SHARE;
 IF action='cancel' THEN actor:=shopping.lock_group_actor(subject,'group_assign');
 ELSIF action IN ('accept','decline') THEN
  actor:=fulfillment.vehicle_registry_captain(subject,false);
  IF actor IS NULL THEN RAISE EXCEPTION 'Captain access denied' USING ERRCODE='42501'; END IF;
 ELSE RAISE EXCEPTION 'Invalid group action' USING ERRCODE='22023'; END IF;
 IF target IS NULL OR target<1 OR expected IS NULL OR expected<1 THEN
  RAISE EXCEPTION 'Invalid group revision' USING ERRCODE='22023'; END IF;
 args:=jsonb_build_array(target,expected);
 prior:=fulfillment.shopping_group_replay(actor,key,action,args);
 IF prior IS NOT NULL THEN RETURN prior; END IF;
 SELECT * INTO g FROM fulfillment.shopping_groups WHERE id=target FOR UPDATE;
 IF NOT FOUND OR (action<>'cancel' AND g.captain_person_id<>actor) THEN RETURN NULL; END IF;
 IF g.state<>'offered' OR g.revision<>expected THEN RAISE EXCEPTION 'Group changed' USING ERRCODE='40001'; END IF;
 IF action='accept' THEN
  IF NOT gate THEN RAISE EXCEPTION 'Vehicle assignment is inactive' USING ERRCODE='40001'; END IF;
  FOR item IN SELECT * FROM fulfillment.shopping_group_items WHERE group_id=target ORDER BY request_id LOOP
   SELECT * INTO req FROM shopping.requests WHERE id=item.request_id FOR UPDATE;
   IF NOT FOUND OR req.state<>'received_hub' OR req.revision<>item.request_revision
    OR NOT EXISTS (SELECT FROM shopping.hub_receipts h JOIN shopping.confirmed_hub_purchases p
      ON p.id=h.purchase_attempt_id AND p.request_id=h.request_id WHERE h.request_id=req.id) THEN
    RAISE EXCEPTION 'Group request changed' USING ERRCODE='40001'; END IF;
   PERFORM shopping.require_active_destination(req.id);
  END LOOP;
  PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.captain_assignment:'||actor::text,0));
  v:=fulfillment.shopping_vehicle(actor);
  IF v IS NULL OR (v->>'vehicleId')::bigint<>g.vehicle_id OR (v->>'selectionRevision')::bigint<>g.selection_revision
   OR (v->>'identityRevision')::bigint<>g.identity_revision THEN
   RAISE EXCEPTION 'Captain or vehicle is no longer eligible' USING ERRCODE='40001'; END IF;
  res:=fulfillment.reserve_vehicle_assignment('shopping',g.id,1,actor,g.vehicle_id,g.selection_revision,g.identity_revision,NULL);
  UPDATE fulfillment.shopping_groups SET state='accepted',reservation_id=(res->>'reservationId')::bigint,
   revision=revision+1 WHERE id=target;
  UPDATE fulfillment.shopping_group_items SET state='at_hub',revision=revision+1 WHERE group_id=target;
  UPDATE shopping.requests r SET state='grouped_assigned',revision=r.revision+1,updated_at=clock_timestamp()
   FROM fulfillment.shopping_group_items i WHERE i.group_id=target AND i.request_id=r.id;
 ELSE
  UPDATE fulfillment.shopping_groups SET state=CASE WHEN action='cancel' THEN 'cancelled' ELSE 'declined' END,
   revision=revision+1 WHERE id=target;
  UPDATE fulfillment.shopping_group_items SET state='cancelled',revision=revision+1 WHERE group_id=target;
 END IF;
 INSERT INTO fulfillment.shopping_group_events(group_id,actor_id,action) VALUES(target,actor,action);
 result:=jsonb_build_object('id',target,'revision',expected+1);
 INSERT INTO fulfillment.shopping_group_commands VALUES(actor,key,action,args,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION shopping.cancel_group_item(subject uuid,key uuid,target bigint,request bigint,
 expected_group bigint,expected_item bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; args jsonb; prior jsonb; result jsonb;
 g fulfillment.shopping_groups; i fulfillment.shopping_group_items; req shopping.requests;
BEGIN
 PERFORM 1 FROM fulfillment.vehicle_assignment_activation WHERE id=1 FOR SHARE;
 actor:=shopping.lock_group_actor(subject,'group_assign');
 IF target IS NULL OR target<1 OR request IS NULL OR request<1 OR expected_group IS NULL OR expected_group<1
 OR expected_item IS NULL OR expected_item<1 THEN RAISE EXCEPTION 'Invalid item revision' USING ERRCODE='22023'; END IF;
 args:=jsonb_build_array(target,request,expected_group,expected_item);
 prior:=fulfillment.shopping_group_replay(actor,key,'cancel_item',args);
 IF prior IS NOT NULL THEN RETURN prior; END IF;
 SELECT * INTO g FROM fulfillment.shopping_groups WHERE id=target FOR UPDATE;
 SELECT * INTO i FROM fulfillment.shopping_group_items WHERE group_id=target AND request_id=request FOR UPDATE;
 IF NOT FOUND OR g.id IS NULL THEN RETURN NULL; END IF;
 SELECT * INTO req FROM shopping.requests WHERE id=request FOR UPDATE;
 IF g.state<>'accepted' OR g.revision<>expected_group OR i.state<>'at_hub' OR i.revision<>expected_item
 OR req.state<>'grouped_assigned' THEN RAISE EXCEPTION 'Group item changed' USING ERRCODE='40001'; END IF;
 UPDATE fulfillment.shopping_group_items SET state='cancelled',revision=revision+1
  WHERE group_id=target AND request_id=request;
 UPDATE shopping.requests SET state='received_hub',revision=revision+1,updated_at=clock_timestamp() WHERE id=request;
 IF NOT EXISTS (SELECT FROM fulfillment.shopping_group_items WHERE group_id=target AND state NOT IN ('cancelled','returned','delivered')) THEN
  PERFORM fulfillment.finish_vehicle_assignment('shopping',target,g.reservation_id,'closed');
  UPDATE fulfillment.shopping_groups SET state='closed',revision=revision+1 WHERE id=target;
 ELSE
  UPDATE fulfillment.shopping_groups SET revision=revision+1 WHERE id=target;
 END IF;
 INSERT INTO fulfillment.shopping_group_events(group_id,request_id,actor_id,action) VALUES(target,request,actor,'cancel_item');
 result:=jsonb_build_object('id',target,'revision',expected_group+1);
 INSERT INTO fulfillment.shopping_group_commands VALUES(actor,key,'cancel_item',args,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.shopping_group_json(g fulfillment.shopping_groups)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',g.id,'captainPersonId',g.captain_person_id,'vehicleId',g.vehicle_id,
  'selectionRevision',g.selection_revision,'identityRevision',g.identity_revision,'state',g.state,'revision',g.revision,
  'items',coalesce((SELECT jsonb_agg(jsonb_build_object('requestId',i.request_id,'revision',i.revision,
    'requestRevision',r.revision,'state',i.state) ORDER BY i.request_id)
   FROM fulfillment.shopping_group_items i JOIN shopping.requests r ON r.id=i.request_id WHERE i.group_id=g.id),'[]'::jsonb));
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION shopping.list_groups(subject uuid,audience text,before_id bigint DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; result jsonb; next_id bigint;
BEGIN
 IF audience='operator' THEN actor:=shopping.lock_group_actor(subject,'group_assign');
 ELSIF audience='captain' THEN
  actor:=fulfillment.vehicle_registry_captain(subject,false);
  IF actor IS NULL THEN RAISE EXCEPTION 'Captain access denied' USING ERRCODE='42501'; END IF;
 ELSE RAISE EXCEPTION 'Invalid audience' USING ERRCODE='22023'; END IF;
 IF before_id IS NOT NULL AND before_id<1 THEN RAISE EXCEPTION 'Invalid cursor' USING ERRCODE='22023'; END IF;
 WITH page AS (
  SELECT g.*,row_number() OVER (ORDER BY g.id DESC) n FROM fulfillment.shopping_groups g
  WHERE (audience='operator' OR g.captain_person_id=actor) AND (before_id IS NULL OR g.id<before_id)
  ORDER BY g.id DESC LIMIT 51
 )
 SELECT coalesce(jsonb_agg(fulfillment.shopping_group_json(g) ORDER BY p.id DESC)
   FILTER (WHERE p.n<=50),'[]'::jsonb), CASE WHEN count(*)>50 THEN min(p.id) FILTER (WHERE p.n<=50) END
 INTO result,next_id FROM page p JOIN fulfillment.shopping_groups g ON g.id=p.id;
 RETURN jsonb_build_object('items',result,'next',next_id);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION shopping.resolve_legacy_group(subject uuid,key uuid,target bigint,expected bigint,note text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; args jsonb; prior jsonb; result jsonb; legacy fulfillment.shopping_legacy_custody;
 req shopping.requests; clean text:=btrim(note); verified_attempt bigint; matches bigint;
 old_receipt shopping.hub_receipts; receipt_id bigint; previous_receipt jsonb;
BEGIN
 actor:=shopping.lock_group_actor(subject,'group_assign');
 PERFORM shopping.lock_hub_actor(subject);
 IF target IS NULL OR target<1 OR expected IS NULL OR expected<1 OR clean IS NULL
 OR char_length(clean) NOT BETWEEN 1 AND 500 OR clean ~ '[[:cntrl:]]' THEN
  RAISE EXCEPTION 'Physical possession evidence required' USING ERRCODE='22023'; END IF;
 args:=jsonb_build_array(target,expected,clean);
 prior:=fulfillment.shopping_group_replay(actor,key,'resolve_legacy',args);
 IF prior IS NOT NULL THEN RETURN prior; END IF;
 SELECT * INTO req FROM shopping.requests WHERE id=target FOR UPDATE;
 SELECT * INTO legacy FROM fulfillment.shopping_legacy_custody WHERE request_id=target FOR UPDATE;
 IF NOT FOUND OR legacy.resolved_at IS NOT NULL
 OR (legacy.old_state='grouped_assigned' AND req.state<>'group_assignment_unverified')
 OR (legacy.old_state='delivered' AND req.state<>'delivery_unverified') OR req.revision<>expected THEN
  RAISE EXCEPTION 'Legacy custody changed' USING ERRCODE='40001'; END IF;
 UPDATE fulfillment.shopping_legacy_custody SET resolved_by=actor,resolution_note=clean,resolution_kind='hub',resolved_at=clock_timestamp()
  WHERE request_id=target;
 -- A physical count cannot establish a missing quote, purchase, or destination.
 SELECT min(p.id),count(*) INTO verified_attempt,matches
  FROM shopping.quotes q JOIN shopping.confirmed_hub_purchases p ON p.request_id=q.request_id
  JOIN shopping.delivery_destinations d ON d.request_id=q.request_id
  WHERE q.request_id=target AND q.revision=req.accepted_quote_revision AND q.accepted_at IS NOT NULL;
 IF matches=1 THEN
  SELECT * INTO old_receipt FROM shopping.hub_receipts WHERE request_id=target FOR UPDATE;
  IF FOUND THEN
   previous_receipt:=to_jsonb(old_receipt);
   UPDATE shopping.hub_receipts SET purchase_attempt_id=verified_attempt,from_revision=req.revision,
    received_by=actor,condition_note=clean,received_at=clock_timestamp()
    WHERE request_id=target RETURNING id INTO receipt_id;
  ELSE
   INSERT INTO shopping.hub_receipts(request_id,purchase_attempt_id,from_revision,received_by,condition_note)
    VALUES(target,verified_attempt,req.revision,actor,clean) RETURNING id INTO receipt_id;
  END IF;
  INSERT INTO shopping.legacy_hub_attestations(request_id,purchase_attempt_id,hub_receipt_id,actor_id,condition_note,previous_receipt)
   VALUES(target,verified_attempt,receipt_id,actor,clean,previous_receipt);
 END IF;
 UPDATE shopping.requests SET state=CASE WHEN matches=1 THEN 'received_hub' ELSE 'legacy_hub_unverified' END,
  revision=revision+1,updated_at=clock_timestamp() WHERE id=target;
 result:=jsonb_build_object('id',target,'revision',expected+1);
 INSERT INTO fulfillment.shopping_group_commands VALUES(actor,key,'resolve_legacy',args,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION shopping.list_legacy_groups(subject uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 PERFORM shopping.lock_group_actor(subject,'group_assign');
 PERFORM shopping.lock_hub_actor(subject);
 RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('requestId',p.request_id,'oldGroup',p.old_group,
   'personId',p.person_id,'revision',p.revision,'oldState',p.old_state) ORDER BY p.request_id DESC)
  FROM (SELECT l.request_id,l.old_group,l.person_id,l.old_state,r.revision FROM fulfillment.shopping_legacy_custody l
   JOIN shopping.requests r ON r.id=l.request_id WHERE l.old_state IN ('grouped_assigned','delivered') AND l.resolved_at IS NULL
   ORDER BY l.request_id DESC LIMIT 50) p),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd

-- Keep physically reconciled records with incomplete commercial evidence
-- visible to their responsible Operators through the existing paged queue.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION shopping.list_operator_requests(subject uuid,before_id bigint DEFAULT NULL)
RETURNS SETOF shopping.request_projection LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
 sourcing boolean:=shopping.has_grant(subject,'sourcing_manage');
 receiving boolean:=shopping.has_grant(subject,'hub_receive');
 assigning boolean:=shopping.has_grant(subject,'group_assign');
BEGIN
 IF NOT (sourcing OR receiving OR assigning) THEN
  RAISE EXCEPTION 'Shopping access denied' USING ERRCODE='42501'; END IF;
 RETURN QUERY SELECT p.* FROM shopping.request_projection p WHERE (before_id IS NULL OR p.id<before_id) AND (
  (sourcing AND p.state IN ('draft','quoted','accepted','purchasing','purchase_unknown','purchased','legacy_hub_unverified'))
  OR (receiving AND p.state IN ('purchased','received_hub','legacy_hub_unverified'))
  OR (assigning AND p.state IN ('received_hub','grouped_assigned','delivered','legacy_hub_unverified'))
 ) ORDER BY p.id DESC LIMIT 50;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.guard_vehicle_assignment_task()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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

REVOKE ALL ON FUNCTION shopping.lock_group_actor(uuid,text),
 fulfillment.shopping_group_replay(bigint,uuid,text,jsonb),
 fulfillment.shopping_vehicle(bigint),fulfillment.shopping_group_json(fulfillment.shopping_groups),
 fulfillment.guard_shopping_custody() FROM PUBLIC,scope_runtime;
REVOKE ALL ON FUNCTION shopping.list_group_candidates(uuid,bigint),
 shopping.create_group(uuid,uuid,bigint,bigint,bigint,bigint,jsonb),
 shopping.respond_group(uuid,uuid,bigint,bigint,text),
 shopping.cancel_group_item(uuid,uuid,bigint,bigint,bigint,bigint),
 shopping.list_groups(uuid,text,bigint),shopping.resolve_legacy_group(uuid,uuid,bigint,bigint,text),
 shopping.list_legacy_groups(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION shopping.list_group_candidates(uuid,bigint),
 shopping.create_group(uuid,uuid,bigint,bigint,bigint,bigint,jsonb),
 shopping.respond_group(uuid,uuid,bigint,bigint,text),
 shopping.cancel_group_item(uuid,uuid,bigint,bigint,bigint,bigint),
 shopping.list_groups(uuid,text,bigint),shopping.resolve_legacy_group(uuid,uuid,bigint,bigint,text),
 shopping.list_legacy_groups(uuid) TO scope_runtime;
