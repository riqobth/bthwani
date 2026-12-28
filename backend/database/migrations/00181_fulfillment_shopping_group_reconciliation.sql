-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_legacy_groups(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 PERFORM fulfillment.lock_group_actor(subject,'group_assign');
 PERFORM shopping.lock_hub_actor(subject);
 RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('requestId',p.request_id,'oldGroup',p.old_group,
   'personId',p.person_id,'revision',p.revision,'oldState',p.old_state) ORDER BY p.request_id DESC)
  FROM (SELECT l.request_id,l.old_group,l.person_id,l.old_state,r.revision FROM fulfillment.shopping_legacy_custody l
   JOIN shopping.requests r ON r.id=l.request_id WHERE l.old_state IN ('grouped_assigned','delivered') AND l.resolved_at IS NULL
   ORDER BY l.request_id DESC LIMIT 50) p),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.list_legacy_groups(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_legacy_groups(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.resolve_legacy_group(subject uuid, key uuid, target bigint, expected bigint, note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; args jsonb; prior jsonb; result jsonb; legacy fulfillment.shopping_legacy_custody;
 req shopping.requests; clean text:=btrim(note);
BEGIN
 actor:=fulfillment.lock_group_actor(subject,'group_assign');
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
 IF shopping.reconcile_legacy_hub_receipt(target,actor,clean) THEN
  PERFORM shopping.transition_group_request(target,req.state,'received_hub',req.revision);
 ELSE
  PERFORM shopping.transition_group_request(target,req.state,'legacy_hub_unverified',req.revision);
 END IF;
 result:=jsonb_build_object('id',target,'revision',expected+1);
 INSERT INTO fulfillment.shopping_group_commands VALUES(actor,key,'resolve_legacy',args,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.resolve_legacy_group(subject uuid, key uuid, target bigint, expected bigint, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.resolve_legacy_group(subject uuid, key uuid, target bigint, expected bigint, note text) TO scope_runtime;
