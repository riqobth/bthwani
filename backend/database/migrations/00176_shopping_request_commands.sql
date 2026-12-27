-- +goose Up
SET LOCAL check_function_bodies = off;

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
REVOKE ALL ON FUNCTION shopping.cancel_request(subject uuid, request_id bigint, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.cancel_request(subject uuid, request_id bigint, expected_revision bigint) TO scope_runtime;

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
REVOKE ALL ON FUNCTION shopping.confirm_legacy_delivery(subject uuid, key uuid, target bigint, expected bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.confirm_legacy_delivery(subject uuid, key uuid, target bigint, expected bigint) TO scope_runtime;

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
REVOKE ALL ON FUNCTION shopping.create_request_with_destination(subject uuid, target_key uuid, target_url text, target_options text, target_quantity bigint, selection jsonb) FROM PUBLIC;
