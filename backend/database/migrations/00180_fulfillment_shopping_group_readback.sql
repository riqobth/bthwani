-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.captain_group_item_details(subject uuid, target bigint, request bigint) RETURNS jsonb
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
REVOKE ALL ON FUNCTION fulfillment.captain_group_item_details(subject uuid, target bigint, request bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.captain_group_item_details(subject uuid, target bigint, request bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.customer_group_deliveries(subject uuid, before_id bigint DEFAULT NULL::bigint) RETURNS jsonb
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
REVOKE ALL ON FUNCTION fulfillment.customer_group_deliveries(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.customer_group_deliveries(subject uuid, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_group_candidates(subject uuid, before_id bigint DEFAULT NULL::bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE candidate record; result jsonb:='[]'; v jsonb; last_id bigint; n int:=0; gate boolean;
BEGIN
 SELECT active INTO gate FROM fulfillment.vehicle_assignment_activation WHERE id=1;
 PERFORM fulfillment.lock_group_actor(subject,'group_assign');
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
REVOKE ALL ON FUNCTION fulfillment.list_group_candidates(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_group_candidates(subject uuid, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_group_hub_items(subject uuid, before_id bigint DEFAULT NULL::bigint) RETURNS jsonb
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
REVOKE ALL ON FUNCTION fulfillment.list_group_hub_items(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_group_hub_items(subject uuid, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_group_ready_requests(subject uuid, before_id bigint DEFAULT NULL::bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb; next_id bigint;
BEGIN
 PERFORM fulfillment.lock_group_actor(subject,'group_assign');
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
REVOKE ALL ON FUNCTION fulfillment.list_group_ready_requests(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_group_ready_requests(subject uuid, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_groups(subject uuid, audience text, before_id bigint DEFAULT NULL::bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; result jsonb; next_id bigint;
BEGIN
 IF audience='operator' THEN actor:=fulfillment.lock_group_actor(subject,'group_assign');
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
REVOKE ALL ON FUNCTION fulfillment.list_groups(subject uuid, audience text, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_groups(subject uuid, audience text, before_id bigint) TO scope_runtime;
