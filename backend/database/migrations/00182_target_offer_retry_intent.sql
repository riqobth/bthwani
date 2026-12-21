-- +goose Up
-- A retry must preserve the selected Captain as well as the original revision.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.offer_to_bthwani_captain(
    subject uuid,
    target_store bigint,
    target_order bigint,
    expected bigint,
    selected_captain bigint
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    actor bigint;
    owner_person bigint;
    ord commerce.orders%ROWTYPE;
    task fulfillment.deliveries%ROWTYPE;
    next_revision bigint;
    offer_window constant interval := interval '5 minutes';
BEGIN
    IF expected IS NULL OR expected < 1 OR selected_captain IS NULL OR selected_captain < 1 THEN
        RETURN -1;
    END IF;
    SELECT person_id INTO actor FROM identity.identity_links
    WHERE provider_subject = subject FOR SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT * INTO ord FROM commerce.orders WHERE id = target_order FOR UPDATE;
    IF NOT FOUND THEN RETURN 0; END IF;
    SELECT m.person_id INTO owner_person FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id = so.merchant_id
    WHERE so.store_id = ord.store_id AND m.state = 'active' FOR SHARE OF so, m;
    IF target_store IS DISTINCT FROM ord.store_id OR actor IS DISTINCT FROM owner_person THEN
        RETURN 0;
    END IF;
    PERFORM 1 FROM identity.store_access_grants
    WHERE store_id = target_store AND person_id = actor AND revoked_at IS NULL FOR SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF ord.revision <> expected THEN
        IF ord.revision - 1 = expected AND EXISTS (
            SELECT 1 FROM fulfillment.events e
            WHERE e.order_id = target_order AND e.revision = ord.revision
              AND e.actor_id = actor AND e.action = 'target_offer'
              AND EXISTS (
                  SELECT 1 FROM fulfillment.deliveries d
                  WHERE d.order_id = target_order AND d.stage = 'offered'
                    AND d.target_captain_id = selected_captain
              )
        ) THEN RETURN ord.revision; END IF;
        RETURN -1;
    END IF;

    IF ord.status <> 'ready' OR ord.handover_method IS DISTINCT FROM 'delivery'
       OR ord.delivery_source IS DISTINCT FROM 'bthwani' THEN
        RETURN -1;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text)
       AND NOT finance.platform_cash_selected(target_order) THEN
        RETURN -1;
    END IF;

    SELECT * INTO task FROM fulfillment.deliveries WHERE order_id = target_order;
    IF NOT (task.order_id IS NULL OR task.stage = 'withdrawn' OR
            (task.stage = 'offered' AND task.offer_expires_at <= clock_timestamp())) THEN
        RETURN -1;
    END IF;

    IF selected_captain IN (ord.customer_person_id, owner_person) THEN
        RETURN -1;
    END IF;
    PERFORM 1 FROM fulfillment.captains c
    WHERE c.person_id = selected_captain AND c.active AND c.available_until > clock_timestamp()
    FOR SHARE OF c;
    IF NOT FOUND THEN RETURN -1; END IF;
    PERFORM 1 FROM fulfillment.captain_vehicles v
    WHERE v.captain_person_id = selected_captain FOR SHARE;
    IF EXISTS (
        SELECT 1 FROM fulfillment.vehicle_safety_holds h
        WHERE h.captain_person_id = selected_captain AND h.released_at IS NULL
    ) THEN RETURN -1; END IF;

    INSERT INTO fulfillment.deliveries(order_id, stage, target_captain_id, offer_expires_at)
    VALUES (target_order, 'offered', selected_captain, clock_timestamp() + offer_window)
    ON CONFLICT (order_id) DO UPDATE
    SET stage = 'offered',
        captain_id = NULL,
        target_captain_id = excluded.target_captain_id,
        offer_expires_at = excluded.offer_expires_at;

    next_revision := commerce.advance_delivery(target_order, false);
    INSERT INTO fulfillment.events(order_id, revision, actor_id, action)
    VALUES (target_order, next_revision, actor, 'target_offer');
    RETURN next_revision;
END;
$$;
-- +goose StatementEnd

-- +goose Down
-- Forward recovery preserves the corrected retry behavior.
