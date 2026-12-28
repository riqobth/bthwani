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

-- +goose StatementBegin
CREATE FUNCTION shopping.transition_group_request(target bigint, previous_state text, next_state text, expected bigint) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NOT ((previous_state='grouped_assigned' AND next_state IN ('received_hub','delivered'))
  OR (previous_state='received_hub' AND next_state='grouped_assigned')
  OR (previous_state='delivery_unverified' AND next_state='legacy_delivery_confirmed')
  OR (previous_state IN ('group_assignment_unverified','delivery_unverified')
      AND next_state IN ('received_hub','legacy_hub_unverified'))) THEN
  RAISE EXCEPTION 'Invalid shopping request transition' USING ERRCODE='22023';
 END IF;
 UPDATE shopping.requests SET state=next_state,revision=revision+1,updated_at=clock_timestamp()
 WHERE id=target AND state=previous_state AND revision=expected;
 IF NOT FOUND THEN RAISE EXCEPTION 'Shopping request changed' USING ERRCODE='40001'; END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.transition_group_request(target bigint, previous_state text, next_state text, expected bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION shopping.reconcile_legacy_hub_receipt(target bigint, actor bigint, clean text) RETURNS boolean
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE req shopping.requests; verified_attempt bigint; matches bigint;
 old_receipt shopping.hub_receipts; receipt_id bigint; previous_receipt jsonb;
BEGIN
 SELECT * INTO STRICT req FROM shopping.requests WHERE id=target FOR UPDATE;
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

 RETURN matches=1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.reconcile_legacy_hub_receipt(target bigint, actor bigint, clean text) FROM PUBLIC;
