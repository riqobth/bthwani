-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.act_group_item(subject uuid, key uuid, target bigint, request bigint, expected_group bigint, expected_item bigint, action text, note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
  PERFORM shopping.transition_group_request(request,req.state,'received_hub',req.revision);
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
REVOKE ALL ON FUNCTION fulfillment.act_group_item(subject uuid, key uuid, target bigint, request bigint, expected_group bigint, expected_item bigint, action text, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.act_group_item(subject uuid, key uuid, target bigint, request bigint, expected_group bigint, expected_item bigint, action text, note text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.cancel_group_item(subject uuid, key uuid, target bigint, request bigint, expected_group bigint, expected_item bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; args jsonb; prior jsonb; result jsonb;
 g fulfillment.shopping_groups; i fulfillment.shopping_group_items; req shopping.requests;
BEGIN
 PERFORM 1 FROM fulfillment.vehicle_assignment_activation WHERE id=1 FOR SHARE;
 actor:=fulfillment.lock_group_actor(subject,'group_assign');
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
 PERFORM shopping.transition_group_request(request,req.state,'received_hub',req.revision);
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
REVOKE ALL ON FUNCTION fulfillment.cancel_group_item(subject uuid, key uuid, target bigint, request bigint, expected_group bigint, expected_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.cancel_group_item(subject uuid, key uuid, target bigint, request bigint, expected_group bigint, expected_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.confirm_group_delivery(subject uuid, key uuid, target bigint, request bigint, expected_item bigint, proof text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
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
 PERFORM shopping.transition_group_request(request,req.state,'delivered',req.revision);
 next_revision:=fulfillment.advance_shopping_group(target,g.reservation_id);
 INSERT INTO fulfillment.shopping_group_events(group_id,request_id,actor_id,action)
  VALUES(target,request,actor,'confirm_delivery');
 result:=jsonb_build_object('id',target,'revision',next_revision);
 RETURN fulfillment.record_shopping_proof_command(actor,key,args,result,digest);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.confirm_group_delivery(subject uuid, key uuid, target bigint, request bigint, expected_item bigint, proof text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.confirm_group_delivery(subject uuid, key uuid, target bigint, request bigint, expected_item bigint, proof text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.create_group(subject uuid, key uuid, captain bigint, vehicle bigint, selection_rev bigint, identity_rev bigint, requests jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; args jsonb; prior jsonb; result jsonb; v jsonb; g bigint; item jsonb;
 req shopping.requests; last_id bigint:=0; rid bigint; rev bigint; gate boolean;
BEGIN
 SELECT active INTO gate FROM fulfillment.vehicle_assignment_activation WHERE id=1 FOR SHARE;
 actor:=fulfillment.lock_group_actor(subject,'group_assign');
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
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.create_group(subject uuid, key uuid, captain bigint, vehicle bigint, selection_rev bigint, identity_rev bigint, requests jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.create_group(subject uuid, key uuid, captain bigint, vehicle bigint, selection_rev bigint, identity_rev bigint, requests jsonb) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.lock_group_actor(subject uuid, capability text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION fulfillment.lock_group_actor(subject uuid, capability text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.respond_group(subject uuid, key uuid, target bigint, expected bigint, action text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; args jsonb; prior jsonb; result jsonb; g fulfillment.shopping_groups;
 req shopping.requests; item fulfillment.shopping_group_items; gate boolean; v jsonb; res jsonb;
BEGIN
 SELECT active INTO gate FROM fulfillment.vehicle_assignment_activation WHERE id=1 FOR SHARE;
 IF action='cancel' THEN actor:=fulfillment.lock_group_actor(subject,'group_assign');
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
  PERFORM shopping.transition_group_request(r.id,r.state,'grouped_assigned',r.revision)
   FROM shopping.requests r JOIN fulfillment.shopping_group_items i ON i.request_id=r.id
   WHERE i.group_id=target ORDER BY r.id;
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
REVOKE ALL ON FUNCTION fulfillment.respond_group(subject uuid, key uuid, target bigint, expected bigint, action text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.respond_group(subject uuid, key uuid, target bigint, expected bigint, action text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.confirm_legacy_delivery(subject uuid, key uuid, target bigint, expected bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
 PERFORM shopping.transition_group_request(target,req.state,'legacy_delivery_confirmed',req.revision);
 result:=jsonb_build_object('id',target,'revision',expected+1);
 INSERT INTO fulfillment.shopping_group_commands VALUES(actor,key,'confirm_legacy',args,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.confirm_legacy_delivery(subject uuid, key uuid, target bigint, expected bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.confirm_legacy_delivery(subject uuid, key uuid, target bigint, expected bigint) TO scope_runtime;
