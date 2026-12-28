-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.act(subject uuid, target_order bigint, expected bigint, action text, proof text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    task fulfillment.deliveries%ROWTYPE;
BEGIN
    -- Checkout locks the Person before the order. Match that order before
    -- checking receipt proof, even when the transition has not run yet.
    PERFORM 1 FROM identity.people p
    JOIN identity.identity_links l ON l.person_id = p.id
    WHERE l.provider_subject = subject FOR KEY SHARE OF p;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF action = 'receive' THEN
        PERFORM 1 FROM commerce.orders o JOIN identity.identity_links l ON l.person_id=o.customer_person_id
        WHERE o.id=target_order AND l.provider_subject=subject FOR UPDATE OF o FOR SHARE OF l;
        IF NOT FOUND THEN RETURN 0; END IF;
        SELECT * INTO task FROM fulfillment.deliveries WHERE order_id=target_order;
        -- A retry after commit is handled by the existing actor/revision event.
        IF task.stage = 'picked_up' THEN
            IF task.retry_after > clock_timestamp() THEN RETURN -1; END IF;
            IF task.handoff_code IS DISTINCT FROM proof THEN
                UPDATE fulfillment.deliveries SET retry_after=clock_timestamp()+interval '3 seconds'
                WHERE order_id=target_order;
                RETURN -1;
            END IF;
        END IF;
    END IF;
    RETURN fulfillment.transition(subject,target_order,expected,action,NULL);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.act(subject uuid, target_order bigint, expected bigint, action text, proof text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.act(subject uuid, target_order bigint, expected bigint, action text, proof text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.rotate_proof() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    NEW.handoff_code := CASE WHEN NEW.stage = 'picked_up' THEN left(gen_random_uuid()::text,8) END;
    NEW.retry_after := NULL;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.rotate_proof() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.transition(subject uuid, target_order bigint, expected bigint, action text, target_store bigint) RETURNS bigint
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT fulfillment.transition_with_vehicle(subject, target_order, expected, action, target_store, NULL, NULL, NULL);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.transition(subject uuid, target_order bigint, expected bigint, action text, target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.withdraw_expired_order_offer(target_order bigint, cutoff timestamptz) RETURNS boolean
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    -- The caller holds the order lock used by delivery transitions.
    IF EXISTS (SELECT FROM fulfillment.deliveries d WHERE d.order_id=target_order AND d.stage<>'withdrawn'
      AND NOT (d.stage='offered' AND d.offer_expires_at IS NOT NULL AND d.offer_expires_at<=cutoff))
    THEN RETURN false; END IF;
    UPDATE fulfillment.deliveries SET stage='withdrawn',offer_expires_at=NULL
    WHERE order_id=target_order AND stage='offered' AND offer_expires_at<=cutoff;
    RETURN true;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.withdraw_expired_order_offer(target_order bigint, cutoff timestamptz) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.attach_arrival_case(target_order bigint, target_case bigint) RETURNS fulfillment.delivery_arrivals
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE arrival fulfillment.delivery_arrivals;
BEGIN
    UPDATE fulfillment.delivery_arrivals SET contact_case_id=target_case
    WHERE order_id=target_order AND contact_case_id IS NULL
    RETURNING * INTO STRICT arrival;
    RETURN arrival;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.attach_arrival_case(target_order bigint, target_case bigint) FROM PUBLIC;
