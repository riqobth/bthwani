-- +goose Up
SET LOCAL check_function_bodies = off;
-- +goose StatementBegin
CREATE FUNCTION shopping.accept_quote(subject uuid, target_request_id bigint, expected_revision bigint, target_quote_revision bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    customer_id bigint;
    req shopping.requests;
    quote shopping.quotes;
BEGIN
    SELECT person_id INTO customer_id FROM identity.identity_links WHERE provider_subject=subject;
    IF customer_id IS NULL THEN
        RAISE EXCEPTION 'Customer identity required' USING ERRCODE='42501';
    END IF;
    SELECT * INTO req FROM shopping.requests
    WHERE id=target_request_id AND customer_person_id=customer_id FOR UPDATE;
    IF NOT FOUND OR req.revision IS DISTINCT FROM expected_revision OR req.state <> 'quoted' THEN
        RAISE EXCEPTION 'Quote missing or revision conflict' USING ERRCODE='PT409';
    END IF;
    SELECT * INTO quote FROM shopping.quotes WHERE request_id=target_request_id
    ORDER BY revision DESC LIMIT 1;
    IF NOT FOUND OR quote.revision IS DISTINCT FROM target_quote_revision OR quote.expires_at <= clock_timestamp()
       OR quote.destination_request_id IS DISTINCT FROM req.id OR quote.estimated_delivery_at IS NULL OR quote.estimated_delivery_at <= clock_timestamp() THEN
        RAISE EXCEPTION 'Quote missing, replaced or expired' USING ERRCODE='PT409';
    END IF;
    PERFORM shopping.require_active_destination(req.id);
    UPDATE shopping.quotes SET accepted_at=clock_timestamp() WHERE id=quote.id;
    UPDATE shopping.requests SET state='accepted',accepted_quote_revision=quote.revision,
      revision=revision+1,updated_at=clock_timestamp() WHERE id=target_request_id RETURNING revision INTO req.revision;
    RETURN req.revision;
END;
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION shopping.attach_destination(subject uuid, target bigint, expected_revision bigint, selection jsonb) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; req shopping.requests; previous shopping.delivery_destinations;
BEGIN
    SELECT p.id INTO person FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
      WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RAISE EXCEPTION 'Customer identity required' USING ERRCODE='42501'; END IF;
    SELECT * INTO req FROM shopping.requests WHERE id=target AND customer_person_id=person FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Shopping request missing' USING ERRCODE='PT409'; END IF;
    SELECT * INTO previous FROM shopping.delivery_destinations WHERE request_id=target;
    IF FOUND THEN
      IF previous.attached_from_revision=expected_revision AND previous.selection=selection THEN
        RETURN expected_revision+1;
      END IF;
      RAISE EXCEPTION 'Destination already bound' USING ERRCODE='PT409';
    END IF;
    IF req.revision IS DISTINCT FROM expected_revision OR req.state NOT IN ('draft','quoted','accepted')
      OR EXISTS (SELECT FROM shopping.purchase_attempts a WHERE a.request_id=target AND a.status IN ('pending','unknown','confirmed')) THEN
      RAISE EXCEPTION 'Destination cannot be attached' USING ERRCODE='PT409';
    END IF;
    PERFORM shopping.capture_destination(subject,target,selection,expected_revision);
    UPDATE shopping.requests SET state='draft',accepted_quote_revision=NULL,revision=revision+1,updated_at=clock_timestamp()
      WHERE id=target;
    RETURN expected_revision+1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION shopping.begin_purchase(subject uuid, target_request_id bigint, expected_revision bigint, target_command_id uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor_id bigint;
    req shopping.requests;
    attempt shopping.purchase_attempts;
    quote shopping.quotes;
BEGIN
    IF NOT shopping.has_grant(subject,'sourcing_manage') THEN
        RAISE EXCEPTION 'Shopping sourcing access denied' USING ERRCODE='42501';
    END IF;
    IF target_command_id IS NULL OR target_command_id='00000000-0000-0000-0000-000000000000'::uuid
       OR expected_revision IS NULL OR expected_revision<1 THEN
        RAISE EXCEPTION 'Purchase command and revision required' USING ERRCODE='22023';
    END IF;
    SELECT person_id INTO actor_id FROM identity.identity_links WHERE provider_subject=subject;
    SELECT * INTO req FROM shopping.requests WHERE id=target_request_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Shopping request missing' USING ERRCODE='PT409'; END IF;
    SELECT * INTO attempt FROM shopping.purchase_attempts WHERE command_id=target_command_id;
    IF FOUND THEN
        IF attempt.request_id=target_request_id AND attempt.expected_revision=begin_purchase.expected_revision
           AND attempt.created_by=actor_id THEN RETURN attempt.expected_revision+1; END IF;
        RAISE EXCEPTION 'Purchase command has different input' USING ERRCODE='PT409';
    END IF;
    IF req.revision<>expected_revision OR req.state<>'accepted' OR req.accepted_quote_revision IS NULL
       OR EXISTS (SELECT FROM shopping.purchase_attempts a WHERE a.request_id=req.id AND a.status IN ('pending','unknown')) THEN
        RAISE EXCEPTION 'Purchase requires an accepted quote without an unresolved attempt' USING ERRCODE='PT409';
    END IF;
    SELECT * INTO quote FROM shopping.quotes q WHERE q.request_id=req.id AND q.revision=req.accepted_quote_revision;
    IF NOT FOUND OR quote.accepted_at IS NULL OR quote.expires_at<=clock_timestamp()
       OR quote.destination_request_id IS DISTINCT FROM req.id OR quote.estimated_delivery_at IS NULL OR quote.estimated_delivery_at<=clock_timestamp()
       OR EXISTS (SELECT FROM shopping.quotes newer WHERE newer.request_id=req.id AND newer.revision>quote.revision) THEN
        RAISE EXCEPTION 'Accepted quote expired or incomplete' USING ERRCODE='PT409';
    END IF;
    PERFORM shopping.require_active_destination(req.id);
    INSERT INTO shopping.purchase_attempts(request_id,command_id,status,created_by,expected_revision,quote_revision)
    VALUES(req.id,target_command_id,'pending',actor_id,req.revision,quote.revision)
    ON CONFLICT (command_id) DO NOTHING RETURNING * INTO attempt;
    IF NOT FOUND THEN
        SELECT * INTO STRICT attempt FROM shopping.purchase_attempts WHERE command_id=target_command_id;
        IF attempt.request_id=target_request_id AND attempt.expected_revision=begin_purchase.expected_revision
           AND attempt.created_by=actor_id THEN RETURN attempt.expected_revision+1; END IF;
        RAISE EXCEPTION 'Purchase command has different input' USING ERRCODE='PT409';
    END IF;
    UPDATE shopping.requests SET state='purchasing',revision=revision+1,updated_at=clock_timestamp()
    WHERE id=req.id;
    RETURN req.revision+1;
END;
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION shopping.cancel_request(subject uuid, request_id bigint, expected_revision bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    customer_id bigint;
    next_rev bigint;
BEGIN
    SELECT l.person_id INTO customer_id
    FROM identity.identity_links l
    WHERE l.provider_subject = subject;
    IF customer_id IS NULL THEN
        RAISE EXCEPTION 'Customer identity required' USING ERRCODE='42501';
    END IF;
    UPDATE shopping.requests
    SET state = 'cancelled',
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE id = request_id
      AND customer_person_id = customer_id
      AND revision = expected_revision
      AND state IN ('draft', 'quoted', 'accepted')
    RETURNING revision INTO next_rev;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Shopping request cannot be cancelled' USING ERRCODE='PT409';
    END IF;
    RETURN next_rev;
END;
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION shopping.capture_destination(subject uuid, target bigint, selection jsonb, from_revision bigint) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    person bigint;
    addr geography.customer_addresses;
    area geography.service_areas;
    city geography.cities;
    address_id bigint;
    address_revision bigint;
    area_id bigint;
    street text;
    recipient text;
    lat double precision;
    lon double precision;
BEGIN
    SELECT p.id INTO person FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
      WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RAISE EXCEPTION 'Customer identity required' USING ERRCODE='42501'; END IF;
    PERFORM 1 FROM shopping.requests WHERE id=target AND customer_person_id=person FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Shopping request missing' USING ERRCODE='PT409'; END IF;
    IF selection IS NULL OR jsonb_typeof(selection)<>'object' THEN
      RAISE EXCEPTION 'Destination required' USING ERRCODE='22023';
    END IF;
    IF selection->>'kind'='saved' THEN
      IF selection-ARRAY['kind','addressId','addressRevision'] <> '{}'::jsonb
         OR jsonb_typeof(selection->'addressId') IS DISTINCT FROM 'number'
         OR jsonb_typeof(selection->'addressRevision') IS DISTINCT FROM 'string'
         OR coalesce(selection->>'addressId','') !~ '^[1-9][0-9]{0,15}$'
         OR coalesce(selection->>'addressRevision','') !~ '^[1-9][0-9]{0,18}$' THEN
        RAISE EXCEPTION 'Invalid saved address selection' USING ERRCODE='22023';
      END IF;
      IF (selection->>'addressId')::numeric>9007199254740991 OR
         (selection->>'addressRevision')::numeric>9223372036854775807 THEN
        RAISE EXCEPTION 'Invalid saved address selection' USING ERRCODE='22023';
      END IF;
      address_id:=(selection->>'addressId')::bigint;
      address_revision:=(selection->>'addressRevision')::bigint;
      SELECT * INTO addr FROM geography.customer_addresses
        WHERE id=address_id AND person_id=person FOR SHARE;
      IF NOT FOUND OR addr.revision<>address_revision THEN
        RAISE EXCEPTION 'Saved address unavailable or changed' USING ERRCODE='PT409';
      END IF;
      area_id:=addr.service_area_id; street:=addr.address; recipient:=addr.recipient_name;
      lat:=addr.latitude; lon:=addr.longitude;
    ELSIF selection->>'kind'='manual' THEN
      IF selection-ARRAY['kind','serviceAreaId','address','recipientName','latitude','longitude'] <> '{}'::jsonb
         OR jsonb_typeof(selection->'serviceAreaId') IS DISTINCT FROM 'number'
         OR jsonb_typeof(selection->'address') IS DISTINCT FROM 'string'
         OR jsonb_typeof(selection->'recipientName') IS DISTINCT FROM 'string'
         OR coalesce(selection->>'serviceAreaId','') !~ '^[1-9][0-9]{0,15}$' THEN
        RAISE EXCEPTION 'Invalid delivery destination' USING ERRCODE='22023';
      END IF;
      IF (selection->>'serviceAreaId')::numeric>9007199254740991 THEN
        RAISE EXCEPTION 'Invalid service area' USING ERRCODE='22023';
      END IF;
      area_id:=(selection->>'serviceAreaId')::bigint;
      street:=selection->>'address'; recipient:=selection->>'recipientName';
      IF (selection ? 'latitude')<>(selection ? 'longitude') THEN
        RAISE EXCEPTION 'Coordinate pair required' USING ERRCODE='22023';
      END IF;
      IF selection ? 'latitude' THEN
        IF jsonb_typeof(selection->'latitude') IS DISTINCT FROM 'number'
           OR jsonb_typeof(selection->'longitude') IS DISTINCT FROM 'number'
           OR (selection->>'latitude')::numeric NOT BETWEEN -90 AND 90
           OR (selection->>'longitude')::numeric NOT BETWEEN -180 AND 180 THEN
          RAISE EXCEPTION 'Invalid coordinates' USING ERRCODE='22023';
        END IF;
        lat:=(selection->>'latitude')::double precision; lon:=(selection->>'longitude')::double precision;
      END IF;
    ELSE
      RAISE EXCEPTION 'Unknown destination selection' USING ERRCODE='22023';
    END IF;
    IF street IS NULL OR char_length(street) NOT BETWEEN 1 AND 240 OR btrim(street)<>street OR street ~ '[[:cntrl:]]'
       OR recipient IS NULL OR char_length(recipient) NOT BETWEEN 1 AND 100 OR btrim(recipient)<>recipient OR recipient ~ '[[:cntrl:]]' THEN
      RAISE EXCEPTION 'Invalid destination text' USING ERRCODE='22023';
    END IF;
    SELECT sa.* INTO area FROM geography.service_areas sa WHERE sa.id=area_id FOR SHARE;
    IF NOT FOUND OR NOT area.active THEN RAISE EXCEPTION 'Service area unavailable' USING ERRCODE='PT409'; END IF;
    SELECT * INTO city FROM geography.cities WHERE id=area.city_id FOR SHARE;
    IF NOT FOUND OR NOT city.active THEN RAISE EXCEPTION 'City unavailable' USING ERRCODE='PT409'; END IF;
    INSERT INTO shopping.delivery_destinations(request_id,selection,source_address_id,source_address_revision,
      service_area_id,service_area_name,city_id,city_name,address,recipient_name,latitude,longitude,attached_from_revision)
    VALUES(target,selection,address_id,address_revision,area.id,area.name,city.id,city.name,street,recipient,lat,lon,from_revision);
END;
$_$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION shopping.confirm_legacy_delivery(subject uuid, key uuid, target bigint, expected bigint) RETURNS jsonb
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
 UPDATE shopping.requests SET state='legacy_delivery_confirmed',revision=revision+1,updated_at=clock_timestamp() WHERE id=target;
 result:=jsonb_build_object('id',target,'revision',expected+1);
 INSERT INTO fulfillment.shopping_group_commands VALUES(actor,key,'confirm_legacy',args,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION shopping.create_request(subject uuid, target_product_url text, target_options text, target_quantity bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    customer_id bigint;
    new_id bigint;
BEGIN
    SELECT l.person_id INTO customer_id
    FROM identity.identity_links l
    WHERE l.provider_subject = subject;
    IF customer_id IS NULL THEN
        RAISE EXCEPTION 'Customer identity required' USING ERRCODE='42501';
    END IF;
    INSERT INTO shopping.requests (customer_person_id, product_url, options_text, quantity)
    VALUES (customer_id, target_product_url, coalesce(target_options, ''), target_quantity)
    RETURNING id INTO new_id;
    RETURN new_id;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION shopping.create_request_for_site(subject uuid, k uuid, u text, opts text, qty bigint, dest jsonb, site bigint) RETURNS TABLE(id bigint, state text, revision bigint)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE person bigint; s shopping.sites; prior shopping.requests; result record; host text;
BEGIN
    SELECT p.id INTO person FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
    WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RAISE EXCEPTION 'Customer required' USING ERRCODE='42501'; END IF;
    SELECT * INTO s FROM shopping.sites WHERE shopping.sites.id=site FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Unknown site' USING ERRCODE='22023'; END IF;
    SELECT * INTO prior FROM shopping.requests WHERE customer_person_id=person AND creation_key=k;
    IF FOUND THEN
        IF prior.site_id IS DISTINCT FROM site THEN RAISE EXCEPTION 'Different site' USING ERRCODE='PT409'; END IF;
    ELSE
        host:=substring(lower(u) from '^https://([a-z0-9.-]+)(?:[/?#]|$)');
        IF NOT s.active OR host IS NULL OR host NOT IN (s.domain,'www.'||s.domain) THEN
            RAISE EXCEPTION 'Link does not match active site' USING ERRCODE='22023';
        END IF;
    END IF;
    SELECT * INTO result FROM shopping.create_request_with_destination(subject,k,u,opts,qty,dest);
    IF prior.id IS NULL THEN UPDATE shopping.requests SET site_id=site,site_name=s.name WHERE shopping.requests.id=result.id; END IF;
    RETURN QUERY SELECT result.id::bigint,result.state::text,result.revision::bigint;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION shopping.create_request_once(subject uuid, target_key uuid, target_product_url text, target_options text, target_quantity bigint) RETURNS TABLE(id bigint, state text, revision bigint)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    customer_id bigint;
    existing shopping.requests;
BEGIN
    IF target_key IS NULL OR target_key = '00000000-0000-0000-0000-000000000000'::uuid THEN
        RAISE EXCEPTION 'Request key required' USING ERRCODE='22023';
    END IF;
    SELECT l.person_id INTO customer_id FROM identity.identity_links l
    WHERE l.provider_subject=subject;
    IF customer_id IS NULL THEN
        RAISE EXCEPTION 'Customer identity required' USING ERRCODE='42501';
    END IF;
    INSERT INTO shopping.requests(customer_person_id,creation_key,product_url,options_text,quantity)
    VALUES(customer_id,target_key,target_product_url,coalesce(target_options,''),target_quantity)
    ON CONFLICT ON CONSTRAINT shopping_request_creation_key DO NOTHING
    RETURNING * INTO existing;
    IF NOT FOUND THEN
        -- A concurrent insertion waits at the unique constraint. This separate
        -- statement reads the committed winner under READ COMMITTED.
        SELECT r.* INTO STRICT existing FROM shopping.requests r
        WHERE r.customer_person_id=customer_id AND r.creation_key=target_key;
        IF existing.product_url IS DISTINCT FROM target_product_url
          OR existing.options_text IS DISTINCT FROM coalesce(target_options,'')
          OR existing.quantity IS DISTINCT FROM target_quantity THEN
            RAISE EXCEPTION 'Request key has different input' USING ERRCODE='PT409';
        END IF;
    END IF;
    RETURN QUERY SELECT existing.id,existing.state,existing.revision;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION shopping.create_request_with_destination(subject uuid, target_key uuid, target_url text, target_options text, target_quantity bigint, selection jsonb) RETURNS TABLE(id bigint, state text, revision bigint)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; req shopping.requests; previous jsonb;
BEGIN
    IF target_key IS NULL OR target_key='00000000-0000-0000-0000-000000000000'::uuid THEN
      RAISE EXCEPTION 'Request key required' USING ERRCODE='22023';
    END IF;
    SELECT p.id INTO person FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
      WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RAISE EXCEPTION 'Customer identity required' USING ERRCODE='42501'; END IF;
    INSERT INTO shopping.requests(customer_person_id,creation_key,product_url,options_text,quantity)
      VALUES(person,target_key,target_url,coalesce(target_options,''),target_quantity)
      ON CONFLICT ON CONSTRAINT shopping_request_creation_key DO NOTHING RETURNING * INTO req;
    IF FOUND THEN
      PERFORM shopping.capture_destination(subject,req.id,selection,NULL);
    ELSE
      SELECT * INTO STRICT req FROM shopping.requests r WHERE r.customer_person_id=person AND r.creation_key=target_key;
      SELECT d.selection INTO previous FROM shopping.delivery_destinations d WHERE d.request_id=req.id AND d.attached_from_revision IS NULL;
      IF req.product_url IS DISTINCT FROM target_url OR req.options_text IS DISTINCT FROM coalesce(target_options,'')
        OR req.quantity IS DISTINCT FROM target_quantity OR previous IS DISTINCT FROM selection THEN
        RAISE EXCEPTION 'Request key has different input' USING ERRCODE='PT409';
      END IF;
    END IF;
    RETURN QUERY SELECT req.id,req.state,req.revision;
END;
$$;
-- +goose StatementEnd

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

CREATE TABLE shopping.delivery_destinations (
    request_id bigint NOT NULL,
    selection jsonb NOT NULL,
    source_address_id bigint,
    source_address_revision bigint,
    service_area_id bigint NOT NULL,
    service_area_name text NOT NULL,
    city_id bigint NOT NULL,
    city_name text NOT NULL,
    address text NOT NULL,
    recipient_name text NOT NULL,
    latitude double precision,
    longitude double precision,
    attached_from_revision bigint,
    captured_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT delivery_destinations_address_check CHECK (((char_length(address) >= 1) AND (char_length(address) <= 240) AND (address = btrim(address)) AND (address !~ '[[:cntrl:]]'::text))),
    CONSTRAINT delivery_destinations_attached_from_revision_check CHECK (((attached_from_revision IS NULL) OR (attached_from_revision > 0))),
    CONSTRAINT delivery_destinations_check CHECK (((source_address_id IS NULL) = (source_address_revision IS NULL))),
    CONSTRAINT delivery_destinations_check1 CHECK ((((latitude IS NULL) AND (longitude IS NULL)) OR ((latitude IS NOT NULL) AND (longitude IS NOT NULL) AND ((latitude >= ('-90'::integer)::double precision) AND (latitude <= (90)::double precision)) AND ((longitude >= ('-180'::integer)::double precision) AND (longitude <= (180)::double precision))))),
    CONSTRAINT delivery_destinations_recipient_name_check CHECK (((char_length(recipient_name) >= 1) AND (char_length(recipient_name) <= 100) AND (recipient_name = btrim(recipient_name)) AND (recipient_name !~ '[[:cntrl:]]'::text)))
);

CREATE TABLE shopping.quotes (
    id bigint NOT NULL,
    request_id bigint NOT NULL,
    revision bigint NOT NULL,
    currency text NOT NULL,
    product_minor bigint NOT NULL,
    international_ship_minor bigint DEFAULT 0 NOT NULL,
    duties_fees_minor bigint DEFAULT 0 NOT NULL,
    local_delivery_minor bigint DEFAULT 0 NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    accepted_at timestamp with time zone,
    created_by bigint NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    estimated_delivery_at timestamp with time zone,
    destination_request_id bigint,
    CONSTRAINT quotes_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT quotes_duties_fees_minor_check CHECK ((duties_fees_minor >= 0)),
    CONSTRAINT quotes_international_ship_minor_check CHECK ((international_ship_minor >= 0)),
    CONSTRAINT quotes_local_delivery_minor_check CHECK ((local_delivery_minor >= 0)),
    CONSTRAINT quotes_product_minor_check CHECK ((product_minor > 0)),
    CONSTRAINT quotes_revision_check CHECK ((revision >= 1)),
    CONSTRAINT shopping_quote_destination_request CHECK (((destination_request_id IS NULL) OR (destination_request_id = request_id))),
    CONSTRAINT shopping_quote_safe_total CHECK ((((((product_minor)::numeric + (international_ship_minor)::numeric) + (duties_fees_minor)::numeric) + (local_delivery_minor)::numeric) <= ('9007199254740991'::bigint)::numeric))
);

CREATE TABLE shopping.requests (
    id bigint NOT NULL,
    customer_person_id bigint NOT NULL,
    product_url text NOT NULL,
    options_text text DEFAULT ''::text NOT NULL,
    quantity bigint NOT NULL,
    state text DEFAULT 'draft'::text NOT NULL,
    accepted_quote_revision bigint,
    purchase_ref text,
    revision bigint DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    creation_key uuid,
    site_id bigint,
    site_name text,
    CONSTRAINT requests_accepted_quote_revision_check CHECK (((accepted_quote_revision IS NULL) OR (accepted_quote_revision >= 1))),
    CONSTRAINT requests_options_text_check CHECK ((char_length(options_text) <= 500)),
    CONSTRAINT requests_product_url_check CHECK (((product_url ~ '^https?://'::text) AND (char_length(product_url) <= 2048))),
    CONSTRAINT requests_purchase_ref_check CHECK (((purchase_ref IS NULL) OR (char_length(purchase_ref) <= 128))),
    CONSTRAINT requests_quantity_check CHECK ((quantity >= 1)),
    CONSTRAINT requests_revision_check CHECK ((revision >= 1)),
    CONSTRAINT requests_state_check CHECK ((state = ANY (ARRAY['draft'::text, 'quoted'::text, 'accepted'::text, 'purchasing'::text, 'purchase_unknown'::text, 'purchased'::text, 'received_hub'::text, 'grouped_assigned'::text, 'delivered'::text, 'group_assignment_unverified'::text, 'delivery_unverified'::text, 'legacy_delivery_confirmed'::text, 'legacy_hub_unverified'::text, 'cancelled'::text]))),
    CONSTRAINT shopping_request_creation_key_nonzero CHECK (((creation_key IS NULL) OR (creation_key <> '00000000-0000-0000-0000-000000000000'::uuid)))
);

CREATE VIEW shopping.request_projection AS
 SELECT id,
    product_url,
    options_text,
    quantity,
    state,
    accepted_quote_revision,
    revision,
    created_at,
    updated_at,
    ( SELECT jsonb_build_object('revision', q.revision, 'currency', q.currency, 'productMinor', q.product_minor, 'internationalShipMinor', q.international_ship_minor, 'dutiesFeesMinor', q.duties_fees_minor, 'localDeliveryMinor', q.local_delivery_minor, 'expiresAt', q.expires_at, 'estimatedDeliveryAt', q.estimated_delivery_at) AS jsonb_build_object
           FROM shopping.quotes q
          WHERE (q.request_id = r.id)
          ORDER BY q.revision DESC
         LIMIT 1) AS quote,
    ( SELECT jsonb_build_object('serviceAreaId', d.service_area_id, 'serviceAreaName', d.service_area_name, 'cityId', d.city_id, 'cityName', d.city_name) AS jsonb_build_object
           FROM shopping.delivery_destinations d
          WHERE (d.request_id = r.id)) AS destination
   FROM shopping.requests r;

CREATE VIEW shopping.customer_request_projection AS
 SELECT p.id,
    p.product_url,
    p.options_text,
    p.quantity,
    p.state,
    p.accepted_quote_revision,
    p.revision,
    p.created_at,
    p.updated_at,
    p.quote,
        CASE
            WHEN (d.request_id IS NULL) THEN NULL::jsonb
            ELSE jsonb_strip_nulls(jsonb_build_object('serviceAreaId', d.service_area_id, 'serviceAreaName', d.service_area_name, 'cityId', d.city_id, 'cityName', d.city_name, 'address', d.address, 'recipientName', d.recipient_name, 'latitude', d.latitude, 'longitude', d.longitude))
        END AS destination
   FROM (shopping.request_projection p
     LEFT JOIN shopping.delivery_destinations d ON ((d.request_id = p.id)));

-- +goose StatementBegin
CREATE FUNCTION shopping.customer_request_with_destination_by_key(subject uuid, target_key uuid) RETURNS SETOF shopping.customer_request_projection
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT p.* FROM shopping.customer_request_projection p JOIN shopping.requests r ON r.id=p.id
 JOIN identity.identity_links l ON l.person_id=r.customer_person_id
 WHERE l.provider_subject=subject AND r.creation_key=target_key;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION shopping.finance_custody_evidence(target_event bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
 SELECT jsonb_build_object(
   'evidenceId',ev.id,'requestId',r.id,'groupId',i.group_id,'itemRevision',i.revision,
   'outcome',i.state,'occurredAt',CASE WHEN i.state='delivered' THEN proof.confirmed_at ELSE ev.recorded_at END,
   'quoteRevision',q.revision,'currency',q.currency,'productMinor',q.product_minor,
   'internationalShipMinor',q.international_ship_minor,'dutiesFeesMinor',q.duties_fees_minor,
   'localDeliveryMinor',q.local_delivery_minor,'purchaseAttemptId',p.id,'hubReceiptId',h.id,
   'settlementState',CASE WHEN i.state='delivered' THEN 'policy_required' ELSE 'not_delivered' END)
 FROM fulfillment.shopping_group_events ev
 JOIN fulfillment.shopping_group_items i ON i.group_id=ev.group_id AND i.request_id=ev.request_id
 JOIN shopping.requests r ON r.id=i.request_id
 JOIN shopping.quotes q ON q.request_id=r.id AND q.revision=r.accepted_quote_revision AND q.accepted_at IS NOT NULL
 JOIN shopping.hub_receipts h ON h.request_id=r.id
 JOIN shopping.confirmed_hub_purchases p ON p.request_id=r.id AND p.id=h.purchase_attempt_id
 LEFT JOIN fulfillment.shopping_group_proofs proof ON proof.group_id=i.group_id AND proof.request_id=r.id
 WHERE ev.id=target_event AND (
   (ev.action='confirm_delivery' AND i.state='delivered' AND proof.confirmed_at IS NOT NULL
     AND proof.confirmed_by=r.customer_person_id)
   OR (ev.action='receive_return' AND i.state='returned' AND ev.condition_note IS NOT NULL))
   AND q.product_minor::numeric+q.international_ship_minor+q.duties_fees_minor+q.local_delivery_minor
       BETWEEN 1 AND 9007199254740991;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION shopping.has_grant(subject uuid, required_capability text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT EXISTS (
        SELECT FROM identity.identity_links l
        JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
        JOIN shopping.grants g ON g.person_id = l.person_id
          AND g.capability = required_capability
          AND g.revoked_at IS NULL
        WHERE l.provider_subject = subject
    );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION shopping.issue_quote(subject uuid, target_request_id bigint, expected_revision bigint, quote_revision bigint, curr text, product_minor bigint, international_ship_minor bigint, duties_fees_minor bigint, local_delivery_minor bigint, expires_at timestamp with time zone) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor_id bigint; next_rev bigint;
BEGIN
    IF NOT shopping.has_grant(subject,'sourcing_manage') THEN
        RAISE EXCEPTION 'Shopping sourcing access denied' USING ERRCODE='42501';
    END IF;
    IF expires_at IS NULL OR expires_at<=clock_timestamp() THEN
        RAISE EXCEPTION 'Quote expiry must be in the future' USING ERRCODE='22023';
    END IF;
    SELECT person_id INTO actor_id FROM identity.identity_links WHERE provider_subject=subject;
    UPDATE shopping.requests r SET state='quoted',accepted_quote_revision=NULL,
      revision=r.revision+1,updated_at=clock_timestamp()
    WHERE r.id=target_request_id AND r.revision=expected_revision AND r.state IN ('draft','quoted','accepted')
      AND NOT EXISTS (SELECT FROM shopping.purchase_attempts a WHERE a.request_id=r.id AND a.status IN ('pending','unknown'))
    RETURNING r.revision INTO next_rev;
    IF NOT FOUND THEN RAISE EXCEPTION 'Shopping request cannot be quoted' USING ERRCODE='PT409'; END IF;
    INSERT INTO shopping.quotes(request_id,revision,currency,product_minor,international_ship_minor,duties_fees_minor,
      local_delivery_minor,expires_at,created_by)
    VALUES(target_request_id,quote_revision,curr,product_minor,international_ship_minor,duties_fees_minor,
      local_delivery_minor,expires_at,actor_id);
    RETURN next_rev;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION shopping.issue_quote_with_estimate(subject uuid, target_request_id bigint, expected_revision bigint, quote_revision bigint, curr text, product_minor bigint, international_ship_minor bigint, duties_fees_minor bigint, local_delivery_minor bigint, expires_at timestamp with time zone, estimated_delivery_at timestamp with time zone) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    next_revision bigint;
    current_quote_revision bigint;
BEGIN
    IF NOT shopping.has_grant(subject,'sourcing_manage') THEN
        RAISE EXCEPTION 'Shopping sourcing access denied' USING ERRCODE='42501';
    END IF;
    -- Serialize the quote sequence with acceptance and other quote writers.
    PERFORM 1 FROM shopping.requests WHERE id=target_request_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Shopping request missing' USING ERRCODE='PT409';
    END IF;
    PERFORM shopping.require_active_destination(target_request_id);
    SELECT coalesce(max(q.revision),0) INTO current_quote_revision
    FROM shopping.quotes q WHERE q.request_id=target_request_id;
    IF quote_revision IS NULL OR quote_revision <> current_quote_revision+1 THEN
        RAISE EXCEPTION 'Quote revision must follow the current quote' USING ERRCODE='PT409';
    END IF;
    IF estimated_delivery_at IS NULL OR estimated_delivery_at <= clock_timestamp() THEN
        RAISE EXCEPTION 'Future delivery estimate required' USING ERRCODE='22023';
    END IF;
    next_revision := shopping.issue_quote(subject,target_request_id,expected_revision,quote_revision,
      curr,product_minor,international_ship_minor,duties_fees_minor,local_delivery_minor,expires_at);
    UPDATE shopping.quotes q SET estimated_delivery_at=issue_quote_with_estimate.estimated_delivery_at,destination_request_id=target_request_id
    WHERE q.request_id=target_request_id AND q.revision=quote_revision;
    RETURN next_revision;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION shopping.list_customer_requests_with_destination(subject uuid, before_id bigint DEFAULT NULL::bigint) RETURNS SETOF shopping.customer_request_projection
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT p.* FROM shopping.customer_request_projection p JOIN shopping.requests r ON r.id=p.id
 JOIN identity.identity_links l ON l.person_id=r.customer_person_id
 WHERE l.provider_subject=subject AND (before_id IS NULL OR p.id<before_id) ORDER BY p.id DESC LIMIT 50;
$$;
-- +goose StatementEnd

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

CREATE TABLE shopping.purchase_attempts (
    id bigint NOT NULL,
    request_id bigint NOT NULL,
    command_id uuid NOT NULL,
    status text NOT NULL,
    external_ref text,
    diagnostic_code text,
    created_by bigint NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    expected_revision bigint,
    quote_revision bigint,
    CONSTRAINT purchase_attempts_diagnostic_code_check CHECK (((diagnostic_code IS NULL) OR (char_length(diagnostic_code) <= 256))),
    CONSTRAINT purchase_attempts_external_ref_check CHECK (((external_ref IS NULL) OR (char_length(external_ref) <= 128))),
    CONSTRAINT purchase_attempts_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'confirmed'::text, 'failed'::text, 'unknown'::text]))),
    CONSTRAINT shopping_purchase_intent_binding CHECK ((((expected_revision IS NULL) AND (quote_revision IS NULL)) OR ((expected_revision IS NOT NULL) AND (quote_revision IS NOT NULL) AND (expected_revision > 0) AND (quote_revision > 0))))
);

CREATE TABLE shopping.purchase_events (
    attempt_id bigint NOT NULL,
    status text NOT NULL,
    from_revision bigint NOT NULL,
    to_revision bigint NOT NULL,
    external_ref text,
    diagnostic_code text,
    recorded_by bigint NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT purchase_events_check CHECK ((to_revision = (from_revision + 1))),
    CONSTRAINT purchase_events_check1 CHECK ((((status = 'confirmed'::text) AND (external_ref IS NOT NULL) AND (btrim(external_ref) <> ''::text)) OR ((status <> 'confirmed'::text) AND (external_ref IS NULL) AND (diagnostic_code IS NOT NULL) AND (btrim(diagnostic_code) <> ''::text)))),
    CONSTRAINT purchase_events_diagnostic_code_check CHECK (((diagnostic_code IS NULL) OR (char_length(diagnostic_code) <= 256))),
    CONSTRAINT purchase_events_external_ref_check CHECK (((external_ref IS NULL) OR (char_length(external_ref) <= 128))),
    CONSTRAINT purchase_events_from_revision_check CHECK ((from_revision > 0)),
    CONSTRAINT purchase_events_status_check CHECK ((status = ANY (ARRAY['confirmed'::text, 'failed'::text, 'unknown'::text])))
);

CREATE VIEW shopping.confirmed_hub_purchases AS
 SELECT a.id,
    a.request_id
   FROM ((shopping.purchase_attempts a
     JOIN shopping.purchase_events e ON (((e.attempt_id = a.id) AND (e.status = 'confirmed'::text))))
     JOIN shopping.requests r ON ((r.id = a.request_id)))
  WHERE ((a.status = 'confirmed'::text) AND (a.expected_revision IS NOT NULL) AND (a.quote_revision = r.accepted_quote_revision) AND (a.external_ref = r.purchase_ref) AND (e.external_ref = r.purchase_ref) AND (e.to_revision <= r.revision));

CREATE TABLE shopping.hub_receipts (
    id bigint NOT NULL,
    request_id bigint NOT NULL,
    condition_note text DEFAULT ''::text NOT NULL,
    received_by bigint NOT NULL,
    received_at timestamp with time zone DEFAULT now() NOT NULL,
    purchase_attempt_id bigint,
    from_revision bigint,
    CONSTRAINT hub_receipts_condition_note_check CHECK ((char_length(condition_note) <= 500)),
    CONSTRAINT shopping_receipt_binding CHECK ((((purchase_attempt_id IS NULL) AND (from_revision IS NULL)) OR ((purchase_attempt_id IS NOT NULL) AND (from_revision IS NOT NULL) AND (from_revision > 0))))
);

CREATE VIEW shopping.hub_request_projection AS
 SELECT r.id,
    r.product_url,
    r.options_text,
    r.quantity,
    r.state,
    r.revision,
    r.purchase_ref,
    h.condition_note,
    h.received_at,
    h.from_revision,
    (EXISTS ( SELECT
           FROM shopping.confirmed_hub_purchases p
          WHERE (p.request_id = r.id))) AS purchase_verified
   FROM (shopping.requests r
     LEFT JOIN shopping.hub_receipts h ON ((h.request_id = r.id)));

-- +goose StatementBegin
CREATE FUNCTION shopping.list_hub_requests(subject uuid, before_id bigint DEFAULT NULL::bigint) RETURNS SETOF shopping.hub_request_projection
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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

-- +goose StatementBegin
CREATE FUNCTION shopping.list_operator_requests(subject uuid, before_id bigint DEFAULT NULL::bigint) RETURNS SETOF shopping.request_projection
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
CREATE FUNCTION shopping.list_sites(subject uuid, include_inactive boolean) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF include_inactive AND NOT shopping.site_operator(subject) THEN RETURN NULL; END IF;
 RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('id',id,'name',name,'domain',domain,'active',active,'revision',revision::text) ORDER BY id)
 FROM shopping.sites WHERE include_inactive OR active),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION shopping.lock_hub_actor(subject uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint;
BEGIN
  SELECT l.person_id INTO actor FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
    JOIN shopping.grants g ON g.person_id=l.person_id AND g.capability='hub_receive' AND g.revoked_at IS NULL
    WHERE l.provider_subject=subject FOR SHARE OF l,o,g;
  IF NOT FOUND THEN RAISE EXCEPTION 'Shopping hub access denied' USING ERRCODE='42501'; END IF;
  RETURN actor;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION shopping.lock_site_publisher(subject uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint;
BEGIN
    SELECT l.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
    JOIN shopping.site_publishers p ON p.person_id=l.person_id AND p.active
    WHERE l.provider_subject=subject
    FOR SHARE OF l, o, p;
    RETURN actor;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION shopping.operator_purchase(subject uuid, target_request_id bigint) RETURNS TABLE(command_id uuid, status text, external_ref text, diagnostic_code text)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF NOT shopping.has_grant(subject,'sourcing_manage') THEN
        RAISE EXCEPTION 'Shopping sourcing access denied' USING ERRCODE='42501';
    END IF;
    RETURN QUERY SELECT a.command_id,a.status,a.external_ref,a.diagnostic_code
      FROM shopping.purchase_attempts a WHERE a.request_id=target_request_id AND a.expected_revision IS NOT NULL
      ORDER BY a.id DESC LIMIT 1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION shopping.record_hub_receipt(subject uuid, target_request_id bigint, expected_revision bigint, note text DEFAULT ''::text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
  actor bigint;
  req shopping.requests;
  receipt shopping.hub_receipts;
  attempt_id bigint;
  clean_note text := btrim(note);
BEGIN
  actor:=shopping.lock_hub_actor(subject);
  IF expected_revision IS NULL OR expected_revision<1 OR clean_note IS NULL OR
     char_length(clean_note) NOT BETWEEN 1 AND 500 OR clean_note ~ '[[:cntrl:]]' THEN
    RAISE EXCEPTION 'Receipt revision and condition required' USING ERRCODE='22023';
  END IF;
  SELECT * INTO req FROM shopping.requests WHERE id=target_request_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Shopping request missing' USING ERRCODE='PT409'; END IF;
  SELECT * INTO receipt FROM shopping.hub_receipts WHERE request_id=req.id;
  IF FOUND THEN
    IF receipt.from_revision=expected_revision AND receipt.received_by=actor AND receipt.condition_note=clean_note THEN
      RETURN receipt.from_revision+1;
    END IF;
    RAISE EXCEPTION 'Receipt already recorded with different input' USING ERRCODE='PT409';
  END IF;
  IF req.state<>'purchased' OR req.revision<>expected_revision OR req.purchase_ref IS NULL THEN
    RAISE EXCEPTION 'Confirmed purchase required for receipt' USING ERRCODE='PT409';
  END IF;
  SELECT id INTO attempt_id FROM shopping.confirmed_hub_purchases
    WHERE request_id=req.id ORDER BY id DESC LIMIT 1;
  IF NOT FOUND THEN RAISE EXCEPTION 'Verified purchase evidence required' USING ERRCODE='PT409'; END IF;
  INSERT INTO shopping.hub_receipts(request_id,condition_note,received_by,purchase_attempt_id,from_revision)
    VALUES(req.id,clean_note,actor,attempt_id,req.revision);
  UPDATE shopping.requests SET state='received_hub',revision=revision+1,updated_at=clock_timestamp() WHERE id=req.id;
  RETURN req.revision+1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION shopping.record_purchase_outcome(subject uuid, target_request_id bigint, expected_revision bigint, target_command_id uuid, outcome text, ext_ref text DEFAULT NULL::text, diag text DEFAULT NULL::text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor_id bigint;
    req shopping.requests;
    attempt shopping.purchase_attempts;
    event shopping.purchase_events;
    next_state text;
    clean_ref text := nullif(btrim(ext_ref),'');
    clean_diag text := nullif(btrim(diag),'');
BEGIN
    IF NOT shopping.has_grant(subject,'sourcing_manage') THEN
        RAISE EXCEPTION 'Shopping sourcing access denied' USING ERRCODE='42501';
    END IF;
    IF outcome IS NULL OR outcome NOT IN ('confirmed','failed','unknown')
       OR (outcome='confirmed' AND (clean_ref IS NULL OR char_length(clean_ref)>128))
       OR (outcome<>'confirmed' AND (clean_ref IS NOT NULL OR clean_diag IS NULL))
       OR (clean_diag IS NOT NULL AND char_length(clean_diag)>256) THEN
        RAISE EXCEPTION 'Valid purchase outcome evidence required' USING ERRCODE='22023';
    END IF;
    SELECT person_id INTO actor_id FROM identity.identity_links WHERE provider_subject=subject;
    SELECT * INTO req FROM shopping.requests WHERE id=target_request_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Shopping request missing' USING ERRCODE='PT409'; END IF;
    SELECT * INTO attempt FROM shopping.purchase_attempts
      WHERE command_id=target_command_id AND request_id=req.id FOR UPDATE;
    IF NOT FOUND OR attempt.expected_revision IS NULL THEN
        RAISE EXCEPTION 'Purchase intent required' USING ERRCODE='PT409';
    END IF;
    SELECT * INTO event FROM shopping.purchase_events WHERE attempt_id=attempt.id AND status=outcome;
    IF FOUND THEN
        IF event.from_revision=expected_revision AND event.recorded_by=actor_id
           AND event.external_ref IS NOT DISTINCT FROM clean_ref AND event.diagnostic_code IS NOT DISTINCT FROM clean_diag THEN
            RETURN event.to_revision;
        END IF;
        RAISE EXCEPTION 'Purchase outcome has different input' USING ERRCODE='PT409';
    END IF;
    IF req.revision IS DISTINCT FROM expected_revision
       OR NOT ((req.state='purchasing' AND attempt.status='pending')
             OR (req.state='purchase_unknown' AND attempt.status='unknown' AND outcome<>'unknown')) THEN
        RAISE EXCEPTION 'Purchase outcome cannot be recorded' USING ERRCODE='PT409';
    END IF;
    next_state := CASE outcome WHEN 'confirmed' THEN 'purchased' WHEN 'failed' THEN 'accepted' ELSE 'purchase_unknown' END;
    INSERT INTO shopping.purchase_events(attempt_id,status,from_revision,to_revision,external_ref,diagnostic_code,recorded_by)
    VALUES(attempt.id,outcome,req.revision,req.revision+1,clean_ref,clean_diag,actor_id);
    UPDATE shopping.purchase_attempts SET status=outcome,external_ref=clean_ref,diagnostic_code=clean_diag,
      updated_at=clock_timestamp() WHERE id=attempt.id;
    UPDATE shopping.requests SET state=next_state,
      purchase_ref=CASE WHEN outcome='confirmed' THEN clean_ref ELSE NULL END,
      revision=revision+1,updated_at=clock_timestamp() WHERE id=req.id;
    RETURN req.revision+1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION shopping.request_site_name(subject uuid, target bigint) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT r.site_name FROM shopping.requests r WHERE r.id=target AND
 (EXISTS(SELECT FROM identity.identity_links l WHERE l.provider_subject=subject AND l.person_id=r.customer_person_id)
 OR shopping.has_grant(subject,'sourcing_manage'));
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION shopping.require_active_destination(target bigint) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE target_area_id bigint; target_city_id bigint; is_active boolean;
BEGIN
    SELECT d.service_area_id,d.city_id INTO target_area_id,target_city_id FROM shopping.delivery_destinations d WHERE d.request_id=target;
    IF NOT FOUND THEN RAISE EXCEPTION 'Delivery destination required' USING ERRCODE='PT409'; END IF;
    SELECT sa.active AND c.active INTO is_active FROM geography.service_areas sa
      JOIN geography.cities c ON c.id=sa.city_id WHERE sa.id=target_area_id AND c.id=target_city_id FOR SHARE OF sa,c;
    IF NOT FOUND OR NOT is_active THEN RAISE EXCEPTION 'Delivery area unavailable' USING ERRCODE='PT409'; END IF;
END;
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION shopping.save_site(subject uuid, target bigint, key uuid, expected bigint, n text, d text, enabled boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE s shopping.sites; prior shopping.site_revisions; actor bigint;
BEGIN
    actor:=shopping.lock_site_publisher(subject);
    IF actor IS NULL THEN RETURN NULL; END IF;
    IF n IS NULL OR char_length(n) NOT BETWEEN 1 AND 80 OR n<>btrim(n) OR n ~ '[[:cntrl:]]'
       OR d IS NULL OR char_length(d)>253
       OR d !~ '^[a-z0-9]+([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]+([a-z0-9-]*[a-z0-9])?)+$'
       OR enabled IS NULL THEN RETURN '400'::jsonb;
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('shopping.sites',0));
    IF target=0 THEN
        IF key IS NULL OR key='00000000-0000-0000-0000-000000000000' THEN RETURN '400'::jsonb; END IF;
        SELECT * INTO s FROM shopping.sites WHERE creation_key=key;
        IF FOUND THEN
            IF s.created_by IS DISTINCT FROM subject THEN RETURN '409'::jsonb; END IF;
            SELECT * INTO prior FROM shopping.site_revisions WHERE site_id=s.id AND revision=1;
            IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
            IF prior.publisher_id IS DISTINCT FROM actor OR (prior.name,prior.domain,prior.active) IS DISTINCT FROM (n,d,enabled) THEN
                RETURN '409'::jsonb;
            END IF;
            RETURN jsonb_build_object('id',prior.site_id,'name',prior.name,'domain',prior.domain,
                                      'active',prior.active,'revision',prior.revision::text);
        END IF;
        IF (SELECT count(*) FROM shopping.sites)>=100 THEN RETURN '409'::jsonb; END IF;
        INSERT INTO shopping.sites(name,domain,active,creation_key,created_by)
        VALUES(n,d,enabled,key,subject) RETURNING * INTO s;
    ELSE
        SELECT * INTO s FROM shopping.sites WHERE id=target FOR UPDATE;
        IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
        IF expected IS NULL OR expected<1 THEN RETURN '409'::jsonb; END IF;
        IF expected<>s.revision THEN
            IF expected<s.revision THEN
                SELECT * INTO prior FROM shopping.site_revisions WHERE site_id=s.id AND revision=expected+1;
                IF FOUND AND prior.publisher_id=actor AND (prior.name,prior.domain,prior.active) IS NOT DISTINCT FROM (n,d,enabled) THEN
                    RETURN jsonb_build_object('id',prior.site_id,'name',prior.name,'domain',prior.domain,
                                              'active',prior.active,'revision',prior.revision::text);
                END IF;
            END IF;
            RETURN '409'::jsonb;
        END IF;
        UPDATE shopping.sites SET name=n,domain=d,active=enabled,revision=revision+1
        WHERE id=target RETURNING * INTO s;
    END IF;
    INSERT INTO shopping.site_revisions(site_id,revision,publisher_id,name,domain,active)
    VALUES(s.id,s.revision,actor,s.name,s.domain,s.active);
    RETURN jsonb_build_object('id',s.id,'name',s.name,'domain',s.domain,'active',s.active,'revision',s.revision::text);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION shopping.site_operator(subject uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT EXISTS (
        SELECT FROM identity.identity_links l
        JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
        JOIN shopping.site_publishers p ON p.person_id=l.person_id AND p.active
        WHERE l.provider_subject=subject
    );
$$;
-- +goose StatementEnd
