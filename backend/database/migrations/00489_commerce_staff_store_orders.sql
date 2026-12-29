-- +goose Up
-- Store order operations use the same revocable, store-scoped staff authority.
-- The epoch lock is held through the transaction, including order transitions.
-- +goose StatementBegin
CREATE FUNCTION commerce.store_order_actor(subject uuid,target_store bigint) RETURNS bigint
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE person bigint; owner_person bigint;
BEGIN
 IF identity.lock_staff_epoch(target_store) IS NULL THEN RETURN NULL; END IF;
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject;
 IF person IS NULL THEN RETURN NULL; END IF;
 owner_person:=identity.current_staff_owner(target_store);
 IF owner_person=person THEN RETURN person; END IF;
 IF identity.authorized_store_staff(subject,target_store,'orders')=person OR
    identity.authorized_store_staff(subject,target_store,'manager')=person THEN RETURN person; END IF;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.store_order_actor(subject uuid,target_store bigint) FROM PUBLIC;

-- The existing owner projections are reused only for this authorized read.
-- Commands always retain the actual actor's subject.
-- +goose StatementBegin
CREATE FUNCTION commerce.store_order_projection_subject(subject uuid,target_store bigint) RETURNS uuid
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE owner_person bigint; owner_subject uuid;
BEGIN
 IF commerce.store_order_actor(subject,target_store) IS NULL THEN RETURN NULL; END IF;
 owner_person:=identity.current_staff_owner(target_store);
 SELECT provider_subject INTO owner_subject FROM identity.identity_links WHERE person_id=owner_person;
 RETURN owner_subject;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.store_order_projection_subject(subject uuid,target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.store_order_projection_subject(subject uuid,target_store bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.order_cancellation_actor(subject uuid,target bigint,target_store bigint) RETURNS bigint
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint;
BEGIN
 IF target_store IS NULL THEN
  SELECT l.person_id INTO actor FROM commerce.orders o JOIN identity.identity_links l
   ON l.person_id=o.customer_person_id AND l.provider_subject=subject
   WHERE o.id=target FOR SHARE OF l;
 ELSE
  IF EXISTS(SELECT FROM commerce.orders WHERE id=target AND store_id=target_store) THEN
   actor:=commerce.store_order_actor(subject,target_store);
  END IF;
 END IF;
 RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.order_cancellation_actor(subject uuid,target bigint,target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.apply_store_transition(subject uuid, target_store bigint, target_order bigint, expected bigint, action text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    required_status text;
    next_status text;
    current_order commerce.orders%ROWTYPE;
BEGIN
    CASE action
        WHEN 'accept' THEN
            required_status := 'pending';
            next_status := 'accepted';
        WHEN 'mark_ready' THEN
            required_status := 'accepted';
            next_status := 'ready';
        WHEN 'complete' THEN
            required_status := 'ready';
            next_status := 'completed';
        ELSE
            RETURN -1;
    END CASE;

    IF commerce.store_order_actor(subject,target_store) IS NULL THEN RETURN 0; END IF;
    SELECT * INTO current_order FROM commerce.orders
     WHERE store_id=target_store AND id=target_order FOR UPDATE;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF current_order.revision <> expected THEN
        IF current_order.revision - 1 = expected AND current_order.status = next_status THEN
            RETURN current_order.revision;
        END IF;
        RETURN -1;
    END IF;

    IF current_order.status <> required_status THEN
        RETURN -1;
    END IF;

    IF action = 'accept' AND (NOT finance.order_acceptance_ready(target_order)
      OR inventory.has_expired_order_lots(target_order)) THEN
        RETURN -1;
    END IF;

    IF action='complete' THEN
        PERFORM commerce.finish_order_stock(target_order,'consumed');
    END IF;

    UPDATE commerce.orders
    SET status = next_status, revision = revision + 1
    WHERE id = target_order;

    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.apply_store_transition(subject uuid, target_store bigint, target_order bigint, expected bigint, action text) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.transition_store_order(subject uuid, target_store bigint, target_order bigint, expected bigint, action text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result bigint; needs_pickup boolean; blocked_delivery boolean; ord commerce.orders%ROWTYPE; actor bigint;
BEGIN
 IF action IN ('accept','reject','mark_ready','complete') THEN
  IF commerce.lock_cancellation_subject(subject) IS NULL OR
     commerce.store_order_actor(subject,target_store) IS NULL THEN RETURN 0; END IF;
 END IF;
 IF action='reject' THEN RETURN commerce.cancel_order_under_policy(subject,target_order,expected,target_store); END IF;
 IF action='replace_expired_lots' THEN
  actor:=inventory.purchase_actor(subject,target_store);
  IF actor IS NULL THEN RETURN 0; END IF;
  SELECT * INTO ord FROM commerce.orders WHERE id=target_order AND store_id=target_store FOR UPDATE;
  IF NOT FOUND THEN RETURN 0; END IF;
  IF expected IS NULL THEN RETURN -1; END IF;
  IF ord.revision<>expected THEN
   IF ord.revision-1=expected AND EXISTS(SELECT FROM inventory.expired_hold_replacements
      WHERE order_id=target_order AND expected_revision=expected AND actor_id=actor)
   THEN RETURN ord.revision; END IF;
   RETURN -1;
  END IF;
  IF ord.status NOT IN ('pending','accepted','ready') OR ord.revision=9223372036854775807 OR
   EXISTS(SELECT FROM fulfillment.deliveries WHERE order_id=target_order AND stage NOT IN ('withdrawn','offered'))
  THEN RETURN -1; END IF;
  IF NOT inventory.replace_expired_order_lots(target_order,expected,actor) THEN RETURN -1; END IF;
  UPDATE commerce.orders SET revision=revision+1 WHERE id=target_order;
  RETURN expected+1;
 END IF;
 IF action IN ('mark_ready','complete') THEN
  -- Authorize before reporting stock conflicts. Replays still use the original transition.
  SELECT o.* INTO ord FROM commerce.orders o
   WHERE o.id=target_order AND o.store_id=target_store FOR UPDATE OF o;
  IF NOT FOUND THEN RETURN 0; END IF;
  IF ord.revision=expected AND inventory.has_expired_order_lots(target_order) THEN RETURN -1; END IF;
 END IF;
 IF action IN ('authorize','reoffer') THEN
  RETURN fulfillment.transition(subject,target_order,expected,action,target_store);
 END IF;
 IF action='complete' THEN
  SELECT o.status='ready' AND o.total_minor>0 AND o.handover_method IS NULL,
         o.handover_method='delivery'
  INTO needs_pickup,blocked_delivery
  FROM commerce.orders o
  WHERE o.id=target_order AND o.store_id=target_store FOR UPDATE OF o;
  IF NOT FOUND THEN RETURN 0; END IF;
  IF blocked_delivery THEN RETURN -1; END IF;
  IF needs_pickup THEN
   PERFORM 1 FROM merchants.store_availability WHERE store_id=target_store AND pickup_enabled FOR SHARE;
   IF NOT FOUND THEN RETURN -1; END IF;
  END IF;
  IF EXISTS(SELECT FROM fulfillment.deliveries WHERE order_id=target_order AND stage NOT IN ('withdrawn','offered')) THEN RETURN -1; END IF;
 END IF;
 result:=commerce.apply_store_transition(subject,target_store,target_order,expected,action);
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.transition_store_order(subject uuid, target_store bigint, target_order bigint, expected bigint, action text) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.transition_store_order(subject uuid, target_store bigint, target_order bigint, expected bigint, action text) TO scope_runtime;

-- Participant safety reads use the same order scope as the operational view.
-- Customer and Captain participation remain independently authorized.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.participant_order_safety(subject uuid,target bigint) RETURNS jsonb
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE sid bigint;
BEGIN
 IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM commerce.customer_orders o WHERE o.provider_subject=subject AND o.id=target)
 AND NOT EXISTS(SELECT FROM fulfillment.captain_board b WHERE b.provider_subject=subject AND b.order_id=target)
 THEN
  SELECT store_id INTO sid FROM commerce.orders WHERE id=target;
  IF sid IS NULL OR commerce.store_order_actor(subject,sid) IS NULL THEN RETURN '404'::jsonb; END IF;
 END IF;
 RETURN jsonb_build_object('orderId',target,'active',commerce.order_safety_active(target));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.participant_order_safety(subject uuid,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.participant_order_safety(subject uuid,target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.participant_order_safety_batch(subject uuid,targets bigint[]) RETURNS jsonb
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE target bigint; item jsonb; items jsonb:='{}'::jsonb; ordered bigint[];
BEGIN
 IF targets IS NULL OR cardinality(targets) NOT BETWEEN 1 AND 50
  OR EXISTS(SELECT FROM unnest(targets) AS t(id) WHERE id IS NULL OR id NOT BETWEEN 1 AND 9007199254740991)
  OR (SELECT count(DISTINCT id) FROM unnest(targets) AS t(id))<>cardinality(targets)
 THEN RETURN '400'::jsonb; END IF;
 -- Lock Store scopes in a consistent order across overlapping batches.
 SELECT array_agg(t.id ORDER BY o.store_id,t.id) INTO ordered FROM unnest(targets) AS t(id)
  LEFT JOIN commerce.orders o ON o.id=t.id;
 FOREACH target IN ARRAY ordered LOOP
  item:=commerce.participant_order_safety(subject,target);
  IF item='404'::jsonb THEN RETURN '404'::jsonb; END IF;
  IF item IS NULL OR jsonb_typeof(item)<>'object' THEN
   RAISE EXCEPTION 'Invalid participant safety projection' USING ERRCODE='23514';
  END IF;
  items:=items||jsonb_build_object(target::text,item);
 END LOOP;
 RETURN jsonb_build_object('items',(SELECT jsonb_agg(items->t.id::text ORDER BY t.n)
  FROM unnest(targets) WITH ORDINALITY AS t(id,n)));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.participant_order_safety_batch(subject uuid,targets bigint[]) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.participant_order_safety_batch(subject uuid,targets bigint[]) TO scope_runtime;
