-- +goose Up
-- Gift Credits (Issues #23, #52, #58, #85; Decisions #134, #135, #140, #159).
-- #134: Gift credits never auto-expire (no_auto_expiry = true).
-- #135: No general discounts on gift-credit purchase (discount_minor = 0).
-- #140: Unverified/unregistered recipients create pending_recipient_verification
--       without debiting the payer wallet.
-- #159: Unused cancellations refund in full to the original payer; partially
--       redeemed cancellations enter exceptional_review for Support & Finance.

CREATE TABLE finance.gift_credits (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    request_id uuid NOT NULL UNIQUE CHECK (request_id <> '00000000-0000-0000-0000-000000000000'),
    payer_person_id bigint NOT NULL REFERENCES identity.people(id),
    recipient_person_id bigint REFERENCES identity.people(id),
    recipient_verified boolean NOT NULL DEFAULT false,
    amount_minor bigint NOT NULL CHECK (amount_minor BETWEEN 1 AND 9007199254740991),
    remaining_minor bigint NOT NULL CHECK (remaining_minor >= 0 AND remaining_minor <= amount_minor),
    discount_minor bigint NOT NULL DEFAULT 0 CHECK (discount_minor = 0),
    currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    no_auto_expiry boolean NOT NULL DEFAULT true CHECK (no_auto_expiry = true),
    eligible_store_ids bigint[],
    payer_debited boolean NOT NULL DEFAULT false,
    state text NOT NULL CHECK (state IN (
        'pending_recipient_verification',
        'active',
        'partially_redeemed',
        'fully_redeemed',
        'cancelled',
        'exceptional_review'
    )),
    revision bigint NOT NULL DEFAULT 1 CHECK (revision >= 1),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    CONSTRAINT gift_credits_pending_state CHECK (
        (state = 'pending_recipient_verification' AND NOT recipient_verified AND NOT payer_debited AND remaining_minor = amount_minor)
        OR state <> 'pending_recipient_verification'
    ),
    CONSTRAINT gift_credits_active_state CHECK (
        (state IN ('active', 'partially_redeemed', 'fully_redeemed') AND recipient_verified AND recipient_person_id IS NOT NULL)
        OR state NOT IN ('active', 'partially_redeemed', 'fully_redeemed')
    ),
    CONSTRAINT gift_credits_remaining_consistency CHECK (
        (state = 'active' AND remaining_minor = amount_minor)
        OR (state = 'partially_redeemed' AND remaining_minor > 0 AND remaining_minor < amount_minor)
        OR (state = 'fully_redeemed' AND remaining_minor = 0)
        OR state IN ('pending_recipient_verification', 'cancelled', 'exceptional_review')
    ),
    CONSTRAINT gift_credits_eligible_stores_check CHECK (
        eligible_store_ids IS NULL OR cardinality(eligible_store_ids) >= 1
    )
);

CREATE INDEX gift_credits_payer_idx
    ON finance.gift_credits (payer_person_id, id DESC);

CREATE INDEX gift_credits_recipient_idx
    ON finance.gift_credits (recipient_person_id, id DESC)
    WHERE recipient_person_id IS NOT NULL;

CREATE TABLE finance.gift_credit_events (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    gift_credit_id bigint NOT NULL REFERENCES finance.gift_credits(id),
    request_id uuid NOT NULL CHECK (request_id <> '00000000-0000-0000-0000-000000000000'),
    event_kind text NOT NULL CHECK (event_kind IN (
        'issued_pending',
        'issued_active',
        'recipient_verified',
        'redeemed',
        'cancelled_full_refund',
        'exceptional_review_opened'
    )),
    actor_person_id bigint NOT NULL REFERENCES identity.people(id),
    amount_minor bigint NOT NULL CHECK (amount_minor BETWEEN 0 AND 9007199254740991),
    remaining_after_minor bigint NOT NULL CHECK (remaining_after_minor >= 0),
    store_id bigint,
    order_id bigint,
    reason text CHECK (
        reason IS NULL OR (
            char_length(reason) BETWEEN 1 AND 240
            AND reason = btrim(reason)
            AND reason !~ '[[:cntrl:]]'
        )
    ),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (gift_credit_id, event_kind, request_id)
);

CREATE INDEX gift_credit_events_credit_idx
    ON finance.gift_credit_events (gift_credit_id, id ASC);

-- +goose StatementBegin
CREATE FUNCTION finance.keep_gift_credit_evidence() RETURNS trigger
    LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
    RAISE EXCEPTION 'gift credit evidence is immutable' USING ERRCODE = '55000';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.keep_gift_credit_evidence() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.gift_credit_json(g finance.gift_credits) RETURNS jsonb
    LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
    SELECT jsonb_build_object(
        'id', g.id,
        'requestId', g.request_id,
        'payerPersonId', g.payer_person_id,
        'recipientPersonId', g.recipient_person_id,
        'recipientVerified', g.recipient_verified,
        'amountMinor', g.amount_minor,
        'remainingMinor', g.remaining_minor,
        'discountMinor', g.discount_minor,
        'currency', g.currency,
        'noAutoExpiry', g.no_auto_expiry,
        'eligibleStoreIds', g.eligible_store_ids,
        'payerDebited', g.payer_debited,
        'state', g.state,
        'revision', g.revision,
        'createdAt', g.created_at,
        'updatedAt', g.updated_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.gift_credit_json(g finance.gift_credits) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.issue_gift_credit(subject uuid, request_key uuid, p_recipient_person_id bigint, p_recipient_verified boolean, p_amount_minor bigint, p_discount_minor bigint, p_currency text, p_eligible_store_ids bigint[]) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    actor bigint;
    existing finance.gift_credits%ROWTYPE;
    created finance.gift_credits%ROWTYPE;
    v_verified boolean;
    v_state text;
    v_debited boolean;
    v_event_kind text;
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
            AND existing.recipient_person_id IS NOT DISTINCT FROM p_recipient_person_id
            AND existing.amount_minor = p_amount_minor
            AND existing.currency = p_currency
            AND existing.eligible_store_ids IS NOT DISTINCT FROM p_eligible_store_ids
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

    v_verified := p_recipient_person_id IS NOT NULL AND coalesce(p_recipient_verified, false);
    IF v_verified THEN
        v_state := 'active';
        v_debited := true;
        v_event_kind := 'issued_active';
    ELSE
        v_state := 'pending_recipient_verification';
        v_debited := false;
        v_event_kind := 'issued_pending';
    END IF;

    INSERT INTO finance.gift_credits (
        request_id, payer_person_id, recipient_person_id, recipient_verified,
        amount_minor, remaining_minor, discount_minor, currency,
        no_auto_expiry, eligible_store_ids, payer_debited, state
    ) VALUES (
        request_key, actor, p_recipient_person_id, v_verified,
        p_amount_minor, p_amount_minor, 0, p_currency,
        true, p_eligible_store_ids, v_debited, v_state
    ) RETURNING * INTO created;

    INSERT INTO finance.gift_credit_events (
        gift_credit_id, request_id, event_kind, actor_person_id,
        amount_minor, remaining_after_minor
    ) VALUES (
        created.id, request_key, v_event_kind, actor,
        created.amount_minor, created.remaining_minor
    );

    RETURN finance.gift_credit_json(created);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.issue_gift_credit(subject uuid, request_key uuid, p_recipient_person_id bigint, p_recipient_verified boolean, p_amount_minor bigint, p_discount_minor bigint, p_currency text, p_eligible_store_ids bigint[]) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.issue_gift_credit(subject uuid, request_key uuid, p_recipient_person_id bigint, p_recipient_verified boolean, p_amount_minor bigint, p_discount_minor bigint, p_currency text, p_eligible_store_ids bigint[]) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.verify_gift_credit_recipient(subject uuid, p_gift_credit_id bigint, request_key uuid, p_recipient_person_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    actor bigint;
    is_operator boolean := false;
    rec finance.gift_credits%ROWTYPE;
BEGIN
    IF subject IS NULL
        OR p_gift_credit_id IS NULL OR p_gift_credit_id NOT BETWEEN 1 AND 9007199254740991
        OR request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'
        OR p_recipient_person_id IS NULL OR p_recipient_person_id NOT BETWEEN 1 AND 9007199254740991
    THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT l.person_id INTO actor
    FROM identity.identity_links l
    WHERE l.provider_subject = subject
    FOR SHARE OF l;
    IF NOT FOUND THEN
        RETURN '403'::jsonb;
    END IF;

    is_operator := EXISTS (
        SELECT FROM operators.operators o
        WHERE o.person_id = actor AND o.state = 'active'
    );

    SELECT * INTO rec
    FROM finance.gift_credits
    WHERE id = p_gift_credit_id
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;

    IF actor <> rec.payer_person_id AND actor <> p_recipient_person_id AND NOT is_operator THEN
        RETURN '403'::jsonb;
    END IF;

    IF EXISTS (
        SELECT FROM finance.gift_credit_events e
        WHERE e.gift_credit_id = p_gift_credit_id
          AND e.event_kind = 'recipient_verified'
          AND e.request_id = request_key
    ) THEN
        IF rec.recipient_person_id = p_recipient_person_id AND rec.recipient_verified THEN
            RETURN finance.gift_credit_json(rec);
        END IF;
        RETURN '409'::jsonb;
    END IF;

    IF rec.state <> 'pending_recipient_verification' THEN
        RETURN '409'::jsonb;
    END IF;

    IF NOT EXISTS (SELECT FROM identity.people WHERE id = p_recipient_person_id) THEN
        RETURN '404'::jsonb;
    END IF;

    UPDATE finance.gift_credits
    SET recipient_person_id = p_recipient_person_id,
        recipient_verified = true,
        payer_debited = true,
        state = 'active',
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE id = p_gift_credit_id
    RETURNING * INTO rec;

    INSERT INTO finance.gift_credit_events (
        gift_credit_id, request_id, event_kind, actor_person_id,
        amount_minor, remaining_after_minor
    ) VALUES (
        rec.id, request_key, 'recipient_verified', actor,
        rec.amount_minor, rec.remaining_minor
    );

    RETURN finance.gift_credit_json(rec);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.verify_gift_credit_recipient(subject uuid, p_gift_credit_id bigint, request_key uuid, p_recipient_person_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.verify_gift_credit_recipient(subject uuid, p_gift_credit_id bigint, request_key uuid, p_recipient_person_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.redeem_gift_credit(subject uuid, p_gift_credit_id bigint, request_key uuid, p_amount_minor bigint, p_store_id bigint, p_order_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    actor bigint;
    is_operator boolean := false;
    rec finance.gift_credits%ROWTYPE;
    prior_event finance.gift_credit_events%ROWTYPE;
    v_remaining bigint;
    v_next_state text;
BEGIN
    IF subject IS NULL
        OR p_gift_credit_id IS NULL OR p_gift_credit_id NOT BETWEEN 1 AND 9007199254740991
        OR request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'
        OR p_amount_minor IS NULL OR p_amount_minor NOT BETWEEN 1 AND 9007199254740991
        OR (p_store_id IS NOT NULL AND p_store_id NOT BETWEEN 1 AND 9007199254740991)
        OR (p_order_id IS NOT NULL AND p_order_id NOT BETWEEN 1 AND 9007199254740991)
    THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT l.person_id INTO actor
    FROM identity.identity_links l
    WHERE l.provider_subject = subject
    FOR SHARE OF l;
    IF NOT FOUND THEN
        RETURN '403'::jsonb;
    END IF;

    is_operator := EXISTS (
        SELECT FROM operators.operators o
        WHERE o.person_id = actor AND o.state = 'active'
    );

    SELECT * INTO rec
    FROM finance.gift_credits
    WHERE id = p_gift_credit_id
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;

    IF actor IS DISTINCT FROM rec.recipient_person_id AND NOT is_operator THEN
        RETURN '403'::jsonb;
    END IF;

    SELECT * INTO prior_event
    FROM finance.gift_credit_events e
    WHERE e.gift_credit_id = p_gift_credit_id
      AND e.event_kind = 'redeemed'
      AND e.request_id = request_key;
    IF FOUND THEN
        IF prior_event.amount_minor = p_amount_minor
            AND prior_event.store_id IS NOT DISTINCT FROM p_store_id
            AND prior_event.order_id IS NOT DISTINCT FROM p_order_id
        THEN
            RETURN finance.gift_credit_json(rec);
        END IF;
        RETURN '409'::jsonb;
    END IF;

    IF rec.state NOT IN ('active', 'partially_redeemed') THEN
        RETURN '409'::jsonb;
    END IF;

    IF rec.eligible_store_ids IS NOT NULL THEN
        IF p_store_id IS NULL OR NOT (p_store_id = ANY (rec.eligible_store_ids)) THEN
            RETURN '409'::jsonb;
        END IF;
    END IF;

    IF p_amount_minor > rec.remaining_minor THEN
        RETURN '409'::jsonb;
    END IF;

    v_remaining := rec.remaining_minor - p_amount_minor;
    IF v_remaining = 0 THEN
        v_next_state := 'fully_redeemed';
    ELSE
        v_next_state := 'partially_redeemed';
    END IF;

    UPDATE finance.gift_credits
    SET remaining_minor = v_remaining,
        state = v_next_state,
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE id = p_gift_credit_id
    RETURNING * INTO rec;

    INSERT INTO finance.gift_credit_events (
        gift_credit_id, request_id, event_kind, actor_person_id,
        amount_minor, remaining_after_minor, store_id, order_id
    ) VALUES (
        rec.id, request_key, 'redeemed', actor,
        p_amount_minor, v_remaining, p_store_id, p_order_id
    );

    RETURN finance.gift_credit_json(rec);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.redeem_gift_credit(subject uuid, p_gift_credit_id bigint, request_key uuid, p_amount_minor bigint, p_store_id bigint, p_order_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.redeem_gift_credit(subject uuid, p_gift_credit_id bigint, request_key uuid, p_amount_minor bigint, p_store_id bigint, p_order_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.cancel_gift_credit(subject uuid, p_gift_credit_id bigint, request_key uuid, p_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    actor bigint;
    is_operator boolean := false;
    rec finance.gift_credits%ROWTYPE;
    v_reason text;
BEGIN
    v_reason := nullif(btrim(coalesce(p_reason, '')), '');
    IF subject IS NULL
        OR p_gift_credit_id IS NULL OR p_gift_credit_id NOT BETWEEN 1 AND 9007199254740991
        OR request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'
        OR (v_reason IS NOT NULL AND (char_length(v_reason) > 240 OR v_reason ~ '[[:cntrl:]]'))
    THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT l.person_id INTO actor
    FROM identity.identity_links l
    WHERE l.provider_subject = subject
    FOR SHARE OF l;
    IF NOT FOUND THEN
        RETURN '403'::jsonb;
    END IF;

    is_operator := EXISTS (
        SELECT FROM operators.operators o
        WHERE o.person_id = actor AND o.state = 'active'
    );

    SELECT * INTO rec
    FROM finance.gift_credits
    WHERE id = p_gift_credit_id
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;

    IF actor <> rec.payer_person_id AND NOT is_operator THEN
        RETURN '403'::jsonb;
    END IF;

    IF EXISTS (
        SELECT FROM finance.gift_credit_events e
        WHERE e.gift_credit_id = p_gift_credit_id
          AND e.request_id = request_key
          AND e.event_kind IN ('cancelled_full_refund', 'exceptional_review_opened')
    ) THEN
        RETURN finance.gift_credit_json(rec);
    END IF;

    IF rec.state IN ('cancelled', 'exceptional_review', 'fully_redeemed') THEN
        RETURN '409'::jsonb;
    END IF;

    IF rec.remaining_minor = rec.amount_minor THEN
        UPDATE finance.gift_credits
        SET remaining_minor = 0,
            payer_debited = false,
            state = 'cancelled',
            revision = revision + 1,
            updated_at = clock_timestamp()
        WHERE id = p_gift_credit_id
        RETURNING * INTO rec;

        INSERT INTO finance.gift_credit_events (
            gift_credit_id, request_id, event_kind, actor_person_id,
            amount_minor, remaining_after_minor, reason
        ) VALUES (
            rec.id, request_key, 'cancelled_full_refund', actor,
            rec.amount_minor, 0, v_reason
        );
    ELSE
        -- Decision #159: partially redeemed gift credits require Support & Finance
        -- exceptional review; no automatic refund is issued.
        UPDATE finance.gift_credits
        SET state = 'exceptional_review',
            revision = revision + 1,
            updated_at = clock_timestamp()
        WHERE id = p_gift_credit_id
        RETURNING * INTO rec;

        INSERT INTO finance.gift_credit_events (
            gift_credit_id, request_id, event_kind, actor_person_id,
            amount_minor, remaining_after_minor, reason
        ) VALUES (
            rec.id, request_key, 'exceptional_review_opened', actor,
            rec.remaining_minor, rec.remaining_minor, v_reason
        );
    END IF;

    RETURN finance.gift_credit_json(rec);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.cancel_gift_credit(subject uuid, p_gift_credit_id bigint, request_key uuid, p_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.cancel_gift_credit(subject uuid, p_gift_credit_id bigint, request_key uuid, p_reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.read_gift_credit(subject uuid, p_gift_credit_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    actor bigint;
    is_operator boolean := false;
    rec finance.gift_credits%ROWTYPE;
    v_events jsonb;
BEGIN
    IF subject IS NULL
        OR p_gift_credit_id IS NULL OR p_gift_credit_id NOT BETWEEN 1 AND 9007199254740991
    THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT l.person_id INTO actor
    FROM identity.identity_links l
    WHERE l.provider_subject = subject
    FOR SHARE OF l;
    IF NOT FOUND THEN
        RETURN '403'::jsonb;
    END IF;

    is_operator := EXISTS (
        SELECT FROM operators.operators o
        WHERE o.person_id = actor AND o.state = 'active'
    );

    SELECT * INTO rec
    FROM finance.gift_credits
    WHERE id = p_gift_credit_id;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;

    IF actor <> rec.payer_person_id
        AND actor IS DISTINCT FROM rec.recipient_person_id
        AND NOT is_operator
    THEN
        RETURN '403'::jsonb;
    END IF;

    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', e.id,
        'requestId', e.request_id,
        'eventKind', e.event_kind,
        'actorPersonId', e.actor_person_id,
        'amountMinor', e.amount_minor,
        'remainingAfterMinor', e.remaining_after_minor,
        'storeId', e.store_id,
        'orderId', e.order_id,
        'reason', e.reason,
        'createdAt', e.created_at
    ) ORDER BY e.id ASC), '[]'::jsonb)
    INTO v_events
    FROM finance.gift_credit_events e
    WHERE e.gift_credit_id = p_gift_credit_id;

    RETURN finance.gift_credit_json(rec) || jsonb_build_object('events', v_events);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.read_gift_credit(subject uuid, p_gift_credit_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.read_gift_credit(subject uuid, p_gift_credit_id bigint) TO scope_runtime;
