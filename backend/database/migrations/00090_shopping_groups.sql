-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION shopping.act_group_item(subject uuid, key uuid, target bigint, request bigint, expected_group bigint, expected_item bigint, action text, note text) RETURNS jsonb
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
REVOKE ALL ON FUNCTION shopping.act_group_item(subject uuid, key uuid, target bigint, request bigint, expected_group bigint, expected_item bigint, action text, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.act_group_item(subject uuid, key uuid, target bigint, request bigint, expected_group bigint, expected_item bigint, action text, note text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.cancel_group_item(subject uuid, key uuid, target bigint, request bigint, expected_group bigint, expected_item bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION shopping.cancel_group_item(subject uuid, key uuid, target bigint, request bigint, expected_group bigint, expected_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.cancel_group_item(subject uuid, key uuid, target bigint, request bigint, expected_group bigint, expected_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.captain_group_item_details(subject uuid, target bigint, request bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION shopping.captain_group_item_details(subject uuid, target bigint, request bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.captain_group_item_details(subject uuid, target bigint, request bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.confirm_group_delivery(subject uuid, key uuid, target bigint, request bigint, expected_item bigint, proof text) RETURNS jsonb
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
 UPDATE shopping.requests SET state='delivered',revision=revision+1,updated_at=clock_timestamp() WHERE id=request;
 next_revision:=fulfillment.advance_shopping_group(target,g.reservation_id);
 INSERT INTO fulfillment.shopping_group_events(group_id,request_id,actor_id,action)
  VALUES(target,request,actor,'confirm_delivery');
 result:=jsonb_build_object('id',target,'revision',next_revision);
 RETURN fulfillment.record_shopping_proof_command(actor,key,args,result,digest);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.confirm_group_delivery(subject uuid, key uuid, target bigint, request bigint, expected_item bigint, proof text) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.confirm_group_delivery(subject uuid, key uuid, target bigint, request bigint, expected_item bigint, proof text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.create_group(subject uuid, key uuid, captain bigint, vehicle bigint, selection_rev bigint, identity_rev bigint, requests jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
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
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.create_group(subject uuid, key uuid, captain bigint, vehicle bigint, selection_rev bigint, identity_rev bigint, requests jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.create_group(subject uuid, key uuid, captain bigint, vehicle bigint, selection_rev bigint, identity_rev bigint, requests jsonb) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.customer_group_deliveries(subject uuid, before_id bigint DEFAULT NULL::bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION shopping.customer_group_deliveries(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.customer_group_deliveries(subject uuid, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.list_group_candidates(subject uuid, before_id bigint DEFAULT NULL::bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION shopping.list_group_candidates(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.list_group_candidates(subject uuid, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.list_group_hub_items(subject uuid, before_id bigint DEFAULT NULL::bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION shopping.list_group_hub_items(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.list_group_hub_items(subject uuid, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.list_group_ready_requests(subject uuid, before_id bigint DEFAULT NULL::bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION shopping.list_group_ready_requests(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.list_group_ready_requests(subject uuid, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.list_groups(subject uuid, audience text, before_id bigint DEFAULT NULL::bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION shopping.list_groups(subject uuid, audience text, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.list_groups(subject uuid, audience text, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.list_legacy_groups(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION shopping.list_legacy_groups(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.list_legacy_groups(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.lock_group_actor(subject uuid, capability text) RETURNS bigint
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
REVOKE ALL ON FUNCTION shopping.lock_group_actor(subject uuid, capability text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION shopping.resolve_legacy_group(subject uuid, key uuid, target bigint, expected bigint, note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION shopping.resolve_legacy_group(subject uuid, key uuid, target bigint, expected bigint, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.resolve_legacy_group(subject uuid, key uuid, target bigint, expected bigint, note text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.respond_group(subject uuid, key uuid, target bigint, expected bigint, action text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION shopping.respond_group(subject uuid, key uuid, target bigint, expected bigint, action text) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.respond_group(subject uuid, key uuid, target bigint, expected bigint, action text) TO scope_runtime;
