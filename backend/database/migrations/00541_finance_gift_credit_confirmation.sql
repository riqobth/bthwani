-- +goose Up
-- Issuance records an unfunded gift. Only payer confirmation can fund it.
DROP FUNCTION finance.issue_gift_credit(uuid, uuid, bigint, boolean, bigint, bigint, text, bigint[]);

ALTER TABLE finance.gift_credits
    ADD COLUMN issued_recipient_person_id bigint REFERENCES identity.people(id),
    ADD COLUMN issued_recipient_recorded boolean NOT NULL DEFAULT false,
    ADD CONSTRAINT gift_credits_issued_recipient_recorded CHECK (
        issued_recipient_recorded OR issued_recipient_person_id IS NULL
    );

-- Earlier confirmation could populate an initially empty recipient. Those
-- events do not preserve the original input, so only backfill unchanged gifts.
UPDATE finance.gift_credits g
SET issued_recipient_person_id = g.recipient_person_id, issued_recipient_recorded = true
WHERE NOT EXISTS (
    SELECT FROM finance.gift_credit_events e
    WHERE e.gift_credit_id = g.id AND e.event_kind = 'recipient_verified'
);

-- +goose StatementBegin
CREATE FUNCTION finance.issue_gift_credit(subject uuid, request_key uuid, p_recipient_person_id bigint, p_amount_minor bigint, p_discount_minor bigint, p_currency text, p_eligible_store_ids bigint[]) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    actor bigint;
    existing finance.gift_credits%ROWTYPE;
    created finance.gift_credits%ROWTYPE;
    v_store_id bigint;
BEGIN
    IF subject IS NULL
        OR request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'
        OR p_amount_minor IS NULL OR p_amount_minor NOT BETWEEN 1 AND 9007199254740991
        OR coalesce(p_discount_minor, 0) <> 0
        OR p_currency IS NULL OR p_currency !~ '^[A-Z]{3}$'
        OR (p_recipient_person_id IS NOT NULL AND p_recipient_person_id NOT BETWEEN 1 AND 9007199254740991)
    THEN
        RETURN '400'::jsonb;
    END IF;

    IF p_eligible_store_ids IS NOT NULL THEN
        IF cardinality(p_eligible_store_ids) < 1 THEN
            RETURN '400'::jsonb;
        END IF;
        FOREACH v_store_id IN ARRAY p_eligible_store_ids LOOP
            IF v_store_id IS NULL OR v_store_id NOT BETWEEN 1 AND 9007199254740991 THEN
                RETURN '400'::jsonb;
            END IF;
        END LOOP;
    END IF;

    SELECT l.person_id INTO actor
    FROM identity.identity_links l
    WHERE l.provider_subject = subject
    FOR SHARE OF l;
    IF NOT FOUND THEN
        RETURN '403'::jsonb;
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('finance:gift-credit:' || request_key::text, 0));

    SELECT * INTO existing
    FROM finance.gift_credits
    WHERE request_id = request_key;
    IF FOUND THEN
        IF existing.payer_person_id = actor
            AND existing.issued_recipient_recorded
            AND existing.issued_recipient_person_id IS NOT DISTINCT FROM p_recipient_person_id
            AND existing.amount_minor = p_amount_minor
            AND existing.currency = p_currency
            AND existing.eligible_store_ids IS NOT DISTINCT FROM p_eligible_store_ids
            AND EXISTS (
                SELECT FROM finance.gift_credit_events e WHERE e.gift_credit_id = existing.id
                  AND e.request_id = request_key
                  AND e.event_kind IN ('issued_pending', 'issued_active')
            )
        THEN
            RETURN finance.gift_credit_json(existing);
        END IF;
        RETURN '409'::jsonb;
    END IF;

    IF p_recipient_person_id IS NOT NULL THEN
        IF NOT EXISTS (SELECT FROM identity.people WHERE id = p_recipient_person_id) THEN
            RETURN '404'::jsonb;
        END IF;
    END IF;

    INSERT INTO finance.gift_credits (
        request_id, payer_person_id, recipient_person_id, issued_recipient_person_id,
        issued_recipient_recorded, recipient_verified,
        amount_minor, remaining_minor, discount_minor, currency,
        no_auto_expiry, eligible_store_ids, payer_debited, state
    ) VALUES (
        request_key, actor, p_recipient_person_id, p_recipient_person_id, true, false,
        p_amount_minor, p_amount_minor, 0, p_currency,
        true, p_eligible_store_ids, false, 'pending_recipient_verification'
    ) RETURNING * INTO created;

    INSERT INTO finance.gift_credit_events (
        gift_credit_id, request_id, event_kind, actor_person_id,
        amount_minor, remaining_after_minor
    ) VALUES (
        created.id, request_key, 'issued_pending', actor,
        created.amount_minor, created.remaining_minor
    );

    RETURN finance.gift_credit_json(created);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.issue_gift_credit(subject uuid, request_key uuid, p_recipient_person_id bigint, p_amount_minor bigint, p_discount_minor bigint, p_currency text, p_eligible_store_ids bigint[]) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.issue_gift_credit(subject uuid, request_key uuid, p_recipient_person_id bigint, p_amount_minor bigint, p_discount_minor bigint, p_currency text, p_eligible_store_ids bigint[]) TO scope_runtime;
