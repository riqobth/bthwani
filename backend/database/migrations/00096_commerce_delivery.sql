-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION commerce.ack_after_delivery_review(subject uuid, target_store bigint, target_order bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; review commerce.after_delivery_reviews%ROWTYPE;
BEGIN
    SELECT m.person_id INTO actor FROM commerce.orders o
    JOIN merchants.store_owners so ON so.store_id=o.store_id
    JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id
    JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
    WHERE o.id=target_order AND o.store_id=target_store AND o.status='completed' AND l.provider_subject=subject
    FOR SHARE OF o,so,m,l,g;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    SELECT * INTO review FROM commerce.after_delivery_reviews WHERE order_id=target_order FOR UPDATE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
    IF review.acknowledged_at IS NULL THEN
        UPDATE commerce.after_delivery_reviews
        SET acknowledged_at=greatest(clock_timestamp(),review.submitted_at),acknowledged_by=actor
        WHERE order_id=target_order RETURNING * INTO STRICT review;
    END IF;
    RETURN commerce.project_after_delivery_review(review);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.ack_after_delivery_review(subject uuid, target_store bigint, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.ack_after_delivery_review(subject uuid, target_store bigint, target_order bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.advance_delivery(target bigint, received boolean) RETURNS bigint
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result bigint;
BEGIN
    UPDATE commerce.orders SET revision=revision+1,
        status=CASE WHEN received THEN 'completed' ELSE status END
    WHERE id=target AND status='ready' RETURNING revision INTO result;
    IF received AND result IS NOT NULL THEN
        PERFORM commerce.finish_order_stock(target,'consumed');
    END IF;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.advance_delivery(target bigint, received boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.apply_store_transition(subject uuid, target_store bigint, target_order bigint, expected bigint, action text) RETURNS bigint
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
        WHEN 'reject' THEN
            required_status := 'pending';
            next_status := 'rejected';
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

    IF current_order.revision <> expected THEN
        IF current_order.revision - 1 = expected AND current_order.status = next_status THEN
            RETURN current_order.revision;
        END IF;
        RETURN -1;
    END IF;

    IF current_order.status <> required_status THEN
        RETURN -1;
    END IF;

    IF action = 'reject' THEN
        PERFORM commerce.restore_order_stock(target_order);
    ELSIF action='complete' THEN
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
CREATE FUNCTION commerce.cancel_customer_order(subject uuid, target_order bigint, expected bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    result bigint;
BEGIN
    result := commerce.cancel_and_restock(subject, target_order, expected);
    IF result > 0 THEN
        PERFORM finance.release_if_held(subject, target_order);
    END IF;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.cancel_customer_order(subject uuid, target_order bigint, expected bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.cancel_customer_order(subject uuid, target_order bigint, expected bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.project_after_delivery_review(r commerce.after_delivery_reviews) RETURNS jsonb
    LANGUAGE sql STABLE STRICT
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object('orderId',r.order_id,'reason',r.reason,
        'submittedAt',r.submitted_at,'acknowledgedAt',r.acknowledged_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.project_after_delivery_review(r commerce.after_delivery_reviews) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.release_coupon_on_order_close() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    PERFORM promotions.release_order_coupon(NEW.id);
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.release_coupon_on_order_close() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.request_after_delivery_review(subject uuid, target bigint, reported_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE order_state text; review commerce.after_delivery_reviews%ROWTYPE;
BEGIN
    IF reported_reason IS NULL OR reported_reason NOT IN ('missing_item','wrong_item','damaged_item')
    THEN RETURN '400'::jsonb; END IF;

    SELECT o.status INTO order_state FROM commerce.orders o
    JOIN identity.identity_links l ON l.person_id=o.customer_person_id
    WHERE l.provider_subject=subject AND o.id=target FOR UPDATE OF o FOR SHARE OF l;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
    IF order_state<>'completed' THEN RETURN '409'::jsonb; END IF;

    INSERT INTO commerce.after_delivery_reviews(order_id,reason) VALUES(target,reported_reason)
    ON CONFLICT (order_id) DO NOTHING;
    SELECT * INTO STRICT review FROM commerce.after_delivery_reviews WHERE order_id=target;
    IF review.reason<>reported_reason THEN RETURN '409'::jsonb; END IF;
    RETURN commerce.project_after_delivery_review(review);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.request_after_delivery_review(subject uuid, target bigint, reported_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.request_after_delivery_review(subject uuid, target bigint, reported_reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.transition_store_order(subject uuid, target_store bigint, target_order bigint, expected bigint, action text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result bigint; needs_pickup boolean; blocked_delivery boolean; ord commerce.orders%ROWTYPE; actor bigint;
BEGIN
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
 IF result>0 AND action='reject' THEN PERFORM finance.release_if_held(subject,target_order); END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.transition_store_order(subject uuid, target_store bigint, target_order bigint, expected bigint, action text) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.transition_store_order(subject uuid, target_store bigint, target_order bigint, expected bigint, action text) TO scope_runtime;
