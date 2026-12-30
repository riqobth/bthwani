-- +goose Up
-- Preserve the assigned Captain as the coordination authority.
-- Fee changes remain unavailable until Finance can fund and post them.

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.order_delivery_reschedule_coordinator(subject uuid, target bigint, target_store bigint) RETURNS bigint
    LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint;
BEGIN
    SELECT d.captain_id INTO actor
    FROM fulfillment.deliveries d
    JOIN commerce.orders o ON o.id = d.order_id
    JOIN identity.identity_links l ON l.person_id = d.captain_id
    WHERE d.order_id = target AND l.provider_subject = subject
      AND (target_store IS NULL OR o.store_id = target_store)
    FOR SHARE OF l;
    RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.order_delivery_reschedule_coordinator(subject uuid, target bigint, target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.order_delivery_reschedule_json(p commerce.order_delivery_reschedule_proposals) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
    SELECT jsonb_build_object(
        'proposalId', p.id,
        'orderId', p.order_id,
        'expectedRevision', p.expected_revision::text,
        'originalWindowStart', p.original_window_start,
        'originalWindowEnd', p.original_window_end,
        'proposedWindowStart', p.proposed_window_start,
        'proposedWindowEnd', p.proposed_window_end,
        'feeDeltaMinor', p.fee_delta_minor,
        'currency', p.currency,
        'reason', p.reason,
        'requiresDeliveryCoordination', (p.assigned_captain_id IS NOT NULL OR coalesce(p.delivery_stage IN ('assigned', 'authorized', 'picked_up'), false)),
        'deliveryCoordinated', COALESCE(c.confirmed, false),
        'coordinationNote', c.note,
        'rejectionPath', d.rejection_path,
        'resultRevision', d.result_revision::text,
        'state', CASE
            WHEN d.proposal_id IS NOT NULL THEN CASE WHEN d.accepted THEN 'accepted' ELSE 'rejected' END
            WHEN o.revision <> p.expected_revision
              OR o.status NOT IN ('pending', 'accepted', 'ready')
              OR (fd.captain_id IS DISTINCT FROM p.assigned_captain_id)
              OR (fd.stage IS DISTINCT FROM p.delivery_stage)
              OR (c.proposal_id IS NOT NULL AND NOT c.confirmed)
            THEN 'stale'
            ELSE 'pending'
        END
    )
    FROM commerce.orders o
    LEFT JOIN fulfillment.deliveries fd ON fd.order_id = o.id
    LEFT JOIN commerce.order_delivery_reschedule_coordinations c ON c.proposal_id = p.id
    LEFT JOIN commerce.order_delivery_reschedule_decisions d ON d.proposal_id = p.id
    WHERE o.id = p.order_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.order_delivery_reschedule_json(p commerce.order_delivery_reschedule_proposals) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.propose_order_delivery_reschedule(subject uuid, target_store bigint, target bigint, expected bigint, request_key uuid, proposed_start timestamptz, proposed_end timestamptz, fee_delta_minor bigint, reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    o commerce.orders%ROWTYPE;
    p commerce.order_delivery_reschedule_proposals%ROWTYPE;
    sched commerce.order_delivery_schedules%ROWTYPE;
    fd fulfillment.deliveries%ROWTYPE;
    actor bigint;
    has_delivery boolean;
BEGIN
    IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991
       OR target_store IS NULL OR target_store NOT BETWEEN 1 AND 9007199254740991
       OR expected IS NULL OR expected < 1
       OR request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'::uuid
       OR proposed_start IS NULL OR proposed_end IS NULL OR proposed_end <= proposed_start
       OR fee_delta_minor IS NULL OR fee_delta_minor NOT BETWEEN -9007199254740991 AND 9007199254740991
       OR reason IS NULL OR char_length(reason) NOT BETWEEN 1 AND 240
       OR reason <> btrim(reason) OR reason ~ '[[:cntrl:]]' THEN
        RETURN '400'::jsonb;
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('commerce:delivery-reschedule-proposal:' || request_key::text, 0));
    actor := commerce.order_delivery_reschedule_actor(subject, target, target_store);
    IF actor IS NULL THEN
        RETURN '404'::jsonb;
    END IF;
    SELECT * INTO o FROM commerce.orders WHERE id = target AND store_id = target_store FOR UPDATE;
    IF NOT FOUND OR commerce.order_delivery_reschedule_actor(subject, target, target_store) IS NULL THEN
        RETURN '404'::jsonb;
    END IF;
    SELECT * INTO p FROM commerce.order_delivery_reschedule_proposals WHERE id = request_key;
    IF FOUND THEN
        IF (p.order_id, p.store_id, p.expected_revision, p.merchant_person_id,
            p.proposed_window_start, p.proposed_window_end, p.fee_delta_minor, p.reason)
           IS DISTINCT FROM (target, target_store, expected, actor, proposed_start, proposed_end, fee_delta_minor, reason) THEN
            RETURN '409'::jsonb;
        END IF;
        RETURN commerce.order_delivery_reschedule_json(p);
    END IF;
    -- Positive or negative fees require an owner-backed financial agreement.
    IF fee_delta_minor <> 0 THEN RETURN '409'::jsonb; END IF;
    IF o.revision <> expected
       OR o.status NOT IN ('pending', 'accepted', 'ready')
       OR o.handover_method IS DISTINCT FROM 'delivery'
       OR o.revision = 9223372036854775807
       OR proposed_start <= clock_timestamp()
       OR EXISTS (
           SELECT 1
           FROM commerce.order_delivery_reschedule_proposals v
           LEFT JOIN commerce.order_delivery_reschedule_decisions d ON d.proposal_id = v.id
           LEFT JOIN commerce.order_delivery_reschedule_coordinations c ON c.proposal_id = v.id
           LEFT JOIN fulfillment.deliveries cur ON cur.order_id = v.order_id
           WHERE v.order_id = target
             AND v.expected_revision = expected
             AND d.proposal_id IS NULL
             AND (c.proposal_id IS NULL OR c.confirmed)
             AND cur.captain_id IS NOT DISTINCT FROM v.assigned_captain_id
             AND cur.stage IS NOT DISTINCT FROM v.delivery_stage
       ) THEN
        RETURN '409'::jsonb;
    END IF;
    SELECT * INTO sched FROM commerce.order_delivery_schedules WHERE order_id = target;
    SELECT * INTO fd FROM fulfillment.deliveries WHERE order_id = target;
    has_delivery := FOUND;
    INSERT INTO commerce.order_delivery_reschedule_proposals(
        id, order_id, store_id, expected_revision, merchant_person_id,
        original_window_start, original_window_end,
        proposed_window_start, proposed_window_end,
        fee_delta_minor, currency, delivery_stage, assigned_captain_id, reason
    ) VALUES (
        request_key, target, target_store, expected, actor,
        sched.window_start, sched.window_end,
        proposed_start, proposed_end,
        fee_delta_minor, o.currency,
        CASE WHEN has_delivery THEN fd.stage ELSE NULL END,
        CASE WHEN has_delivery THEN fd.captain_id ELSE NULL END,
        reason
    ) RETURNING * INTO p;
    RETURN commerce.order_delivery_reschedule_json(p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.propose_order_delivery_reschedule(subject uuid, target_store bigint, target bigint, expected bigint, request_key uuid, proposed_start timestamptz, proposed_end timestamptz, fee_delta_minor bigint, reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.propose_order_delivery_reschedule(subject uuid, target_store bigint, target bigint, expected bigint, request_key uuid, proposed_start timestamptz, proposed_end timestamptz, fee_delta_minor bigint, reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.coordinate_order_delivery_reschedule(subject uuid, target bigint, target_store bigint, proposal uuid, expected bigint, request_key uuid, confirmed boolean, note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    o commerce.orders%ROWTYPE;
    p commerce.order_delivery_reschedule_proposals%ROWTYPE;
    c commerce.order_delivery_reschedule_coordinations%ROWTYPE;
    fd fulfillment.deliveries%ROWTYPE;
    has_delivery boolean;
    actor bigint;
BEGIN
    IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991
       OR proposal IS NULL OR expected IS NULL OR expected < 1
       OR request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'::uuid
       OR confirmed IS NULL
       OR (note IS NOT NULL AND (char_length(note) NOT BETWEEN 1 AND 240 OR note <> btrim(note) OR note ~ '[[:cntrl:]]')) THEN
        RETURN '400'::jsonb;
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('commerce:delivery-reschedule-coord:' || request_key::text, 0));
    actor := commerce.order_delivery_reschedule_coordinator(subject, target, target_store);
    IF actor IS NULL THEN
        RETURN '404'::jsonb;
    END IF;
    SELECT * INTO o FROM commerce.orders WHERE id = target FOR UPDATE;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;
    SELECT * INTO p FROM commerce.order_delivery_reschedule_proposals WHERE id = proposal AND order_id = target FOR UPDATE;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;
    SELECT * INTO c FROM commerce.order_delivery_reschedule_coordinations WHERE request_id = request_key;
    IF FOUND THEN
        IF (c.proposal_id, c.actor_person_id, c.confirmed, c.note) IS DISTINCT FROM (proposal, actor, confirmed, note) THEN
            RETURN '409'::jsonb;
        END IF;
        RETURN commerce.order_delivery_reschedule_json(p);
    END IF;
    SELECT * INTO fd FROM fulfillment.deliveries WHERE order_id = target FOR SHARE;
    has_delivery := FOUND;
    IF NOT has_delivery OR fd.captain_id IS DISTINCT FROM actor THEN RETURN '409'::jsonb; END IF;
    IF EXISTS (SELECT 1 FROM commerce.order_delivery_reschedule_coordinations WHERE proposal_id = proposal)
       OR EXISTS (SELECT 1 FROM commerce.order_delivery_reschedule_decisions WHERE proposal_id = proposal)
       OR p.expected_revision <> expected
       OR o.revision <> expected
       OR o.status NOT IN ('pending', 'accepted', 'ready')
       OR (CASE WHEN has_delivery THEN fd.captain_id ELSE NULL END) IS DISTINCT FROM p.assigned_captain_id
       OR (CASE WHEN has_delivery THEN fd.stage ELSE NULL END) IS DISTINCT FROM p.delivery_stage THEN
        RETURN '409'::jsonb;
    END IF;
    INSERT INTO commerce.order_delivery_reschedule_coordinations(
        proposal_id, request_id, actor_person_id, captain_id, delivery_stage, confirmed, note
    ) VALUES (
        proposal, request_key, actor,
        CASE WHEN has_delivery THEN fd.captain_id ELSE NULL END,
        CASE WHEN has_delivery THEN fd.stage ELSE NULL END,
        confirmed, note
    );
    RETURN commerce.order_delivery_reschedule_json(p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.coordinate_order_delivery_reschedule(subject uuid, target bigint, target_store bigint, proposal uuid, expected bigint, request_key uuid, confirmed boolean, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.coordinate_order_delivery_reschedule(subject uuid, target bigint, target_store bigint, proposal uuid, expected bigint, request_key uuid, confirmed boolean, note text) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.decide_order_delivery_reschedule(subject uuid, target bigint, proposal uuid, expected bigint, request_key uuid, accept boolean, accept_fee_delta boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    o commerce.orders%ROWTYPE;
    p commerce.order_delivery_reschedule_proposals%ROWTYPE;
    c commerce.order_delivery_reschedule_coordinations%ROWTYPE;
    d commerce.order_delivery_reschedule_decisions%ROWTYPE;
    fd fulfillment.deliveries%ROWTYPE;
    has_delivery boolean;
    has_coord boolean;
    actor bigint;
    result bigint;
    rej_path text;
BEGIN
    IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991
       OR proposal IS NULL OR expected IS NULL OR expected < 1
       OR request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'::uuid
       OR accept IS NULL OR accept_fee_delta IS NULL THEN
        RETURN '400'::jsonb;
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('commerce:delivery-reschedule-decision:' || request_key::text, 0));
    actor := commerce.order_delivery_reschedule_actor(subject, target, NULL);
    IF actor IS NULL THEN
        RETURN '404'::jsonb;
    END IF;
    SELECT * INTO o FROM commerce.orders WHERE id = target FOR UPDATE;
    IF NOT FOUND OR commerce.order_delivery_reschedule_actor(subject, target, NULL) IS DISTINCT FROM actor THEN
        RETURN '404'::jsonb;
    END IF;
    SELECT * INTO p FROM commerce.order_delivery_reschedule_proposals WHERE id = proposal AND order_id = target FOR UPDATE;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;
    SELECT * INTO d FROM commerce.order_delivery_reschedule_decisions WHERE request_id = request_key;
    IF FOUND THEN
        IF (d.proposal_id, d.payer_person_id, d.accepted, d.accepted_fee_delta, p.expected_revision)
           IS DISTINCT FROM (proposal, actor, accept, accept_fee_delta, expected) THEN
            RETURN '409'::jsonb;
        END IF;
        RETURN commerce.order_delivery_reschedule_json(p);
    END IF;
    IF EXISTS (SELECT 1 FROM commerce.order_delivery_reschedule_decisions WHERE proposal_id = proposal)
       OR p.expected_revision <> expected
       OR o.revision <> expected
       OR o.revision = 9223372036854775807
       OR o.status NOT IN ('pending', 'accepted', 'ready') THEN
        RETURN '409'::jsonb;
    END IF;
    result := expected;
    IF accept AND p.fee_delta_minor <> 0 THEN RETURN '409'::jsonb; END IF;
    IF accept THEN
        SELECT * INTO fd FROM fulfillment.deliveries WHERE order_id = target FOR SHARE;
        has_delivery := FOUND;
        IF (CASE WHEN has_delivery THEN fd.captain_id ELSE NULL END) IS DISTINCT FROM p.assigned_captain_id
           OR (CASE WHEN has_delivery THEN fd.stage ELSE NULL END) IS DISTINCT FROM p.delivery_stage THEN
            RETURN '409'::jsonb;
        END IF;
        SELECT * INTO c FROM commerce.order_delivery_reschedule_coordinations WHERE proposal_id = proposal;
        has_coord := FOUND;
        IF (p.assigned_captain_id IS NOT NULL OR p.delivery_stage IN ('assigned', 'authorized', 'picked_up'))
           AND (NOT has_coord OR NOT c.confirmed) THEN
            RETURN '409'::jsonb;
        END IF;
        IF has_coord AND NOT c.confirmed THEN
            RETURN '409'::jsonb;
        END IF;
        IF p.fee_delta_minor <> 0 AND NOT accept_fee_delta THEN
            RETURN '409'::jsonb;
        END IF;
        result := expected + 1;
        rej_path := NULL;
        INSERT INTO commerce.order_delivery_schedules(order_id, window_start, window_end, revision, source_proposal_id, updated_at)
        VALUES (target, p.proposed_window_start, p.proposed_window_end, result, proposal, clock_timestamp())
        ON CONFLICT (order_id) DO UPDATE
            SET window_start = EXCLUDED.window_start,
                window_end = EXCLUDED.window_end,
                revision = EXCLUDED.revision,
                source_proposal_id = EXCLUDED.source_proposal_id,
                updated_at = EXCLUDED.updated_at;
        UPDATE commerce.orders SET revision = result WHERE id = target;
    ELSE
        rej_path := CASE WHEN o.status IN ('pending', 'accepted') THEN 'cancellation_policy' ELSE 'support_review' END;
    END IF;
    INSERT INTO commerce.order_delivery_reschedule_decisions(
        proposal_id, request_id, payer_person_id, accepted, accepted_fee_delta, rejection_path, result_revision
    ) VALUES (
        proposal, request_key, actor, accept, accept_fee_delta, rej_path, result
    );
    RETURN commerce.order_delivery_reschedule_json(p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.decide_order_delivery_reschedule(subject uuid, target bigint, proposal uuid, expected bigint, request_key uuid, accept boolean, accept_fee_delta boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.decide_order_delivery_reschedule(subject uuid, target bigint, proposal uuid, expected bigint, request_key uuid, accept boolean, accept_fee_delta boolean) TO scope_runtime;
