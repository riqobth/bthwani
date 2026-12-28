-- +goose Up
SET LOCAL check_function_bodies = off;

-- Decision #272: Pickup orders have NULL delivery_source and are not eligible
-- for peak delivery Captain assignment. Return 409 instead of a NULL
-- deliverySource payload that fails strict contract validation with 503.

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.list_operator_peak_dispatch_candidates(subject uuid, target_order bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    ord commerce.orders%ROWTYPE;
    task fulfillment.deliveries%ROWTYPE;
    owner_person bigint;
    gate_active boolean;
    stage_text text;
    items jsonb;
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF target_order IS NULL OR target_order < 1 THEN RETURN '400'::jsonb; END IF;

    SELECT * INTO ord FROM commerce.orders WHERE id = target_order;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
    IF ord.delivery_source IS NULL THEN RETURN '409'::jsonb; END IF;

    SELECT * INTO task FROM fulfillment.deliveries WHERE order_id = target_order;
    IF task.order_id IS NULL THEN
        stage_text := NULL;
    ELSIF task.stage = 'offered' AND task.offer_expires_at <= statement_timestamp() THEN
        stage_text := 'expired';
    ELSE
        stage_text := task.stage;
    END IF;

    SELECT m.person_id INTO owner_person
    FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id = so.merchant_id
    WHERE so.store_id = ord.store_id AND m.state = 'active';

    SELECT active INTO gate_active FROM fulfillment.vehicle_assignment_activation WHERE id = 1;

    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'captainId', q.person_id,
        'activeDeliveries', q.active_deliveries,
        'peakCap', 3,
        'availableSeconds', q.available_seconds
    ) ORDER BY q.active_deliveries ASC, q.person_id ASC), '[]'::jsonb)
    INTO items
    FROM (
        SELECT
            c.person_id,
            (SELECT count(*)::integer FROM fulfillment.deliveries d
             WHERE d.captain_id = c.person_id
               AND d.stage IN ('assigned', 'authorized', 'picked_up')) AS active_deliveries,
            GREATEST(0, ceil(EXTRACT(epoch FROM (c.available_until - statement_timestamp()))))::integer AS available_seconds
        FROM fulfillment.captains c
        WHERE c.active
          AND c.available_until > statement_timestamp()
          AND c.person_id <> ord.customer_person_id
          AND (owner_person IS NULL OR c.person_id <> owner_person)
          AND (ord.delivery_source = 'bthwani' OR EXISTS (
              SELECT 1 FROM fulfillment.memberships ms
              WHERE ms.person_id = c.person_id AND ms.store_id = ord.store_id AND ms.active
          ))
          AND NOT EXISTS (
              SELECT 1 FROM fulfillment.vehicle_registry_selections sel
              JOIN fulfillment.registered_vehicle_holds h ON h.vehicle_id = sel.vehicle_id AND h.released_at IS NULL
              WHERE sel.captain_person_id = c.person_id
          )
          AND NOT EXISTS (
              SELECT 1 FROM fulfillment.vehicle_assignment_reservations r
              WHERE r.captain_person_id = c.person_id
                AND r.released_at IS NULL
                AND r.kind <> 'store'
          )
          AND (NOT gate_active OR EXISTS (SELECT FROM fulfillment.eligible_store_vehicle(c.person_id)))
    ) q
    WHERE q.active_deliveries < 3;

    RETURN jsonb_build_object(
        'orderId', ord.id,
        'revision', ord.revision::text,
        'deliverySource', ord.delivery_source,
        'deliveryStage', stage_text,
        'maxPeakActive', 3,
        'candidates', items
    );
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.list_operator_peak_dispatch_candidates(subject uuid, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_operator_peak_dispatch_candidates(subject uuid, target_order bigint) TO scope_runtime;
