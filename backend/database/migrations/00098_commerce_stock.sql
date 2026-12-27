-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION commerce.cancel_and_restock(subject uuid, target_order bigint, expected bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    current_order commerce.orders%ROWTYPE;
    cutoff timestamptz;
BEGIN
    SELECT o.* INTO current_order
    FROM commerce.orders o
    JOIN identity.identity_links l ON l.person_id = o.customer_person_id AND l.provider_subject = subject
    WHERE o.id = target_order
    FOR UPDATE OF o;
    IF NOT FOUND THEN RETURN 0; END IF;
    IF expected IS NULL THEN RETURN -1; END IF;

    IF current_order.revision <> expected THEN
        IF current_order.revision - 1 = expected AND current_order.status = 'cancelled' THEN
            RETURN current_order.revision;
        END IF;
        RETURN -1;
    END IF;

    IF current_order.status <> 'pending' THEN
        IF current_order.status <> 'ready' OR current_order.handover_method = 'pickup' THEN
            RETURN -1;
        END IF;
        -- Fulfillment transitions also hold this order lock. Do not release
        -- stock or funds if an offer is active or any Captain is committed.
        cutoff := clock_timestamp();
        IF EXISTS (
            SELECT FROM fulfillment.deliveries d
            WHERE d.order_id = target_order AND d.stage <> 'withdrawn'
              AND NOT (d.stage = 'offered' AND d.offer_expires_at IS NOT NULL AND d.offer_expires_at <= cutoff)
        ) THEN RETURN -1; END IF;
        -- A stale unclaimed offer no longer appears as live progress, but its
        -- historic offer and events remain. This rolls back with any release failure.
        UPDATE fulfillment.deliveries SET stage = 'withdrawn', offer_expires_at = NULL
        WHERE order_id = target_order AND stage = 'offered' AND offer_expires_at <= cutoff;
    END IF;

    PERFORM commerce.restore_order_stock(target_order);

    UPDATE commerce.orders
    SET status = 'cancelled', revision = revision + 1
    WHERE id = target_order;

    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.cancel_and_restock(subject uuid, target_order bigint, expected bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.capture_order_pack_measurement() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 INSERT INTO commerce.order_pack_measurements(order_id,item_id,kind,base_amount)
 SELECT NEW.order_id,NEW.item_id,f.kind,f.base_amount
 FROM inventory.fixed_sale_packs f WHERE f.stock_id=NEW.catalog_stock_id;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.capture_order_pack_measurement() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.finish_order_stock(target_order bigint, disposition text) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    -- Parent locks serialize releases with the same transfers and reservations.
    PERFORM s.id FROM inventory.stock s
    WHERE s.id IN (SELECT oi.catalog_stock_id FROM commerce.order_items oi WHERE oi.order_id=target_order)
    ORDER BY s.id FOR UPDATE OF s;
    PERFORM s.id FROM inventory.stock s
    WHERE s.id IN (SELECT oi.stock_id FROM commerce.order_items oi WHERE oi.order_id=target_order)
    ORDER BY s.id FOR UPDATE OF s;
    PERFORM inventory.finish_reservation(target_order,d.stock_id,disposition)
    FROM (SELECT DISTINCT stock_id FROM commerce.order_items WHERE order_id=target_order) d
    ORDER BY d.stock_id;
    IF disposition='released' THEN
        PERFORM catalog.bump_stock_offer_revisions(d.stock_id)
        FROM (SELECT DISTINCT catalog_stock_id AS stock_id FROM commerce.order_items WHERE order_id=target_order) d
        ORDER BY d.stock_id;
    END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.finish_order_stock(target_order bigint, disposition text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.measured_quantity_projection(target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('kind',m.kind,'baseUnit',inventory.measured_base_unit(m.kind),
  'requestedBase',m.requested_base,'basisBase',m.basis_base,'rateMinor',m.rate_minor,
  'currency',m.currency,'offerRevision',m.offer_revision::text,'amountMinor',m.amount_minor)
 FROM commerce.order_measured_quantities m WHERE m.order_id=target_order AND m.item_id=target_item;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.measured_quantity_projection(target_order bigint, target_item bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.restore_order_stock(target_order bigint) RETURNS void
    LANGUAGE sql
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT commerce.finish_order_stock(target_order,'released');
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.restore_order_stock(target_order bigint) FROM PUBLIC;
