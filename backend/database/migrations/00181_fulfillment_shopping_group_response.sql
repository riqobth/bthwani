-- +goose Up
SET LOCAL check_function_bodies = off;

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
