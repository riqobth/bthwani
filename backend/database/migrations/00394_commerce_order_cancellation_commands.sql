-- +goose Up
-- Cancellation decisions retain the actor and the exact committed revision.
CREATE TABLE commerce.order_cancellation_decisions (
 order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 actor_role text NOT NULL CHECK(actor_role IN ('customer','merchant')),
 expected_revision bigint NOT NULL CHECK(expected_revision>0),
 policy_version bigint NOT NULL REFERENCES commerce.order_cancellation_policies(version),
 financial_effect text NOT NULL CHECK(financial_effect IN ('unpaid','released')),
 decided_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

-- +goose StatementBegin
CREATE FUNCTION commerce.lock_cancellation_subject(subject uuid) RETURNS bigint
 LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT p.id FROM identity.people p JOIN identity.identity_links l ON l.person_id=p.id
 WHERE l.provider_subject=subject FOR KEY SHARE OF p;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.lock_cancellation_subject(subject uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.order_cancellation_actor(subject uuid,target bigint,target_store bigint) RETURNS bigint
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint;
BEGIN
 IF target_store IS NULL THEN
  SELECT l.person_id INTO actor FROM commerce.orders o JOIN identity.identity_links l
   ON l.person_id=o.customer_person_id AND l.provider_subject=subject
   WHERE o.id=target FOR SHARE OF l;
 ELSE
  SELECT m.person_id INTO actor FROM commerce.orders o
   JOIN merchants.store_owners so ON so.store_id=o.store_id
   JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
   JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
   JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
   WHERE o.id=target AND o.store_id=target_store FOR SHARE OF so,m,l,g;
 END IF;
 RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.order_cancellation_actor(subject uuid,target bigint,target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.order_cancellation_preview(subject uuid,target bigint,target_store bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE o commerce.orders%ROWTYPE; p commerce.order_cancellation_policies%ROWTYPE;
 policy bigint; reason text; effect text; permitted boolean;
BEGIN
 IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991
  OR (target_store IS NOT NULL AND target_store NOT BETWEEN 1 AND 9007199254740991)
 THEN RETURN '400'::jsonb; END IF;
 -- Establish the Person lock before the order, matching checkout and payment.
 -- Check scope before taking an order lock and recheck it after locking.
 IF commerce.lock_cancellation_subject(subject) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF commerce.order_cancellation_actor(subject,target,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO o FROM commerce.orders WHERE id=target FOR SHARE;
 IF NOT FOUND OR commerce.order_cancellation_actor(subject,target,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT s.policy_version INTO policy FROM commerce.order_cancellation_snapshots s WHERE s.order_id=target;
 IF policy IS NOT NULL THEN SELECT * INTO STRICT p FROM commerce.order_cancellation_policies WHERE version=policy; END IF;
 IF o.status NOT IN ('pending','accepted','ready') OR (target_store IS NOT NULL AND o.status<>'pending') THEN
  reason:='phase';
 ELSIF policy IS NULL THEN reason:='unconfigured';
 ELSE
  permitted:=CASE WHEN target_store IS NOT NULL THEN p.merchant_reject_pending
    WHEN o.status='pending' THEN p.customer_pending WHEN o.status='accepted' THEN p.customer_accepted
    ELSE p.customer_ready END;
  IF NOT permitted THEN reason:='policy';
  ELSIF EXISTS(SELECT FROM fulfillment.deliveries d WHERE d.order_id=target AND d.stage<>'withdrawn'
    AND NOT(d.stage='offered' AND d.offer_expires_at IS NOT NULL AND d.offer_expires_at<=clock_timestamp()))
  THEN reason:='custody';
  ELSE
   effect:=finance.order_cancellation_effect(target);
   IF effect='unpaid' THEN reason:='allowed';
   ELSIF effect='held' THEN reason:='allowed'; effect:='release_hold';
   ELSE reason:='financial_review'; effect:='review'; END IF;
  END IF;
 END IF;
 RETURN jsonb_build_object('orderId',o.id,'revision',o.revision::text,'policyVersion',policy,
  'allowed',reason='allowed','reason',reason,'effect',effect);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.order_cancellation_preview(subject uuid,target bigint,target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.order_cancellation_preview(subject uuid,target bigint,target_store bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.cancel_order_under_policy(subject uuid,target bigint,expected bigint,target_store bigint) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE o commerce.orders%ROWTYPE; actor bigint; role_name text; final_status text; prior commerce.order_cancellation_decisions%ROWTYPE;
 preview jsonb; effect text; released text;
BEGIN
 IF commerce.lock_cancellation_subject(subject) IS NULL THEN RETURN 0; END IF;
 IF commerce.order_cancellation_actor(subject,target,target_store) IS NULL THEN RETURN 0; END IF;
 SELECT * INTO o FROM commerce.orders WHERE id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN 0; END IF;
 actor:=commerce.order_cancellation_actor(subject,target,target_store);
 IF actor IS NULL THEN RETURN 0; END IF;
 IF expected IS NULL OR expected<1 THEN RETURN -1; END IF;
 role_name:=CASE WHEN target_store IS NULL THEN 'customer' ELSE 'merchant' END;
 final_status:=CASE WHEN target_store IS NULL THEN 'cancelled' ELSE 'rejected' END;
 SELECT * INTO prior FROM commerce.order_cancellation_decisions WHERE order_id=target;
 IF FOUND THEN
  IF prior.actor_id=actor AND prior.actor_role=role_name AND prior.expected_revision=expected
   AND o.status=final_status AND o.revision=expected+1 THEN RETURN o.revision; END IF;
  RETURN -1;
 END IF;
 IF o.revision<>expected OR o.revision=9223372036854775807 THEN RETURN -1; END IF;
 preview:=commerce.order_cancellation_preview(subject,target,target_store);
 IF jsonb_typeof(preview)<>'object' OR preview->>'allowed'<>'true' THEN RETURN -1; END IF;
 effect:=CASE preview->>'effect' WHEN 'unpaid' THEN 'unpaid' WHEN 'release_hold' THEN 'held' ELSE NULL END;
 IF effect IS NULL THEN RETURN -1; END IF;
 -- Fulfillment uses the same order lock for assignment and custody.
 IF NOT fulfillment.withdraw_expired_order_offer(target,clock_timestamp()) THEN RETURN -1; END IF;
 PERFORM commerce.restore_order_stock(target);
 UPDATE commerce.orders SET status=final_status,revision=revision+1 WHERE id=target;
 released:=finance.release_cancellation_effect(subject,target);
 IF (effect='unpaid' AND released<>'unpaid') OR (effect='held' AND released<>'released') THEN
  RAISE EXCEPTION 'Cancellation financial effect changed' USING ERRCODE='23514';
 END IF;
 -- The promotion is restored only after the financial effect is confirmed.
 PERFORM promotions.release_order_coupon(target);
 INSERT INTO commerce.order_cancellation_decisions(order_id,actor_id,actor_role,expected_revision,policy_version,financial_effect)
 VALUES(target,actor,role_name,expected,(preview->>'policyVersion')::bigint,released);
 RETURN expected+1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.cancel_order_under_policy(subject uuid,target bigint,expected bigint,target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.cancel_customer_order(subject uuid,target_order bigint,expected bigint) RETURNS bigint
 LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT commerce.cancel_order_under_policy(subject,target_order,expected,NULL);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.cancel_customer_order(subject uuid,target_order bigint,expected bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.cancel_customer_order(subject uuid,target_order bigint,expected bigint) TO scope_runtime;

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

    SELECT o.* INTO current_order
    FROM commerce.orders o
    JOIN merchants.store_owners so ON so.store_id = o.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id AND l.provider_subject = subject
    JOIN identity.store_access_grants g ON g.store_id = o.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE o.store_id = target_store AND o.id = target_order
    FOR UPDATE OF o;
    IF NOT FOUND THEN RETURN 0; END IF;

    -- Recheck and hold the authorization facts after obtaining the order lock.
    PERFORM 1 FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
    JOIN identity.store_access_grants g ON g.store_id=so.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
    WHERE so.store_id=target_store FOR SHARE OF so,m,l,g;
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
   JOIN merchants.store_owners so ON so.store_id=o.store_id
   JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
   JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
   JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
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
  FROM commerce.orders o JOIN commerce.store_orders s ON s.id=o.id
  WHERE o.id=target_order AND s.store_id=target_store AND s.provider_subject=subject FOR UPDATE OF o;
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

DROP FUNCTION commerce.cancel_and_restock(uuid,bigint,bigint);
