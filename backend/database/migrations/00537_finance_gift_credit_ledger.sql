-- +goose Up
-- Wire real double-entry finance.journal_entries and finance.postings into gift-credit lifecycle.
SET LOCAL check_function_bodies = off;

ALTER TABLE finance.journal_entries DROP CONSTRAINT journal_entries_reference_type_check;
ALTER TABLE finance.journal_entries ADD CONSTRAINT journal_entries_reference_type_check CHECK
 (reference_type IN (
  'topup','order_hold','order_release','order_settle','cod_collect','cod_handover',
  'payout_hold','payout_release','payout_settle','captain_earn','order_refund',
  'period_adjustment','captain_tip','order_item_release',
  'gift_credit_issue','gift_credit_redeem','gift_credit_refund'
 ));

ALTER TABLE finance.gift_credit_events
  ADD COLUMN IF NOT EXISTS journal_entry_id bigint REFERENCES finance.journal_entries(id);

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.issue_gift_credit(subject uuid, request_key uuid, p_recipient_person_id bigint, p_recipient_verified boolean, p_amount_minor bigint, p_discount_minor bigint, p_currency text, p_eligible_store_ids bigint[]) RETURNS jsonb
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
    v_src bigint;
    v_dst bigint;
    v_src_bal bigint;
    v_dst_bal bigint;
    v_entry bigint;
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
        v_src := finance.ensure_account('customer', actor, 'available', p_currency);
        v_dst := finance.ensure_account('platform', 0, 'escrow', p_currency);
        PERFORM id FROM finance.accounts WHERE id IN (v_src, v_dst) ORDER BY id FOR UPDATE;
        SELECT balance_minor INTO v_src_bal FROM finance.accounts WHERE id = v_src;
        SELECT balance_minor INTO v_dst_bal FROM finance.accounts WHERE id = v_dst;
        IF v_src_bal < p_amount_minor OR (v_dst_bal::numeric + p_amount_minor) > 9007199254740991 THEN
            RETURN '409'::jsonb;
        END IF;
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

    IF v_verified THEN
        v_entry := finance.next_entry(
            'gift_credit_issue:' || created.id::text,
            'gift_credit_issue',
            created.id,
            p_currency,
            p_amount_minor
        );
        INSERT INTO finance.postings(entry_id, account_id, amount_minor)
        VALUES (v_entry, v_src, -p_amount_minor), (v_entry, v_dst, p_amount_minor);
        UPDATE finance.accounts SET balance_minor = balance_minor - p_amount_minor WHERE id = v_src;
        UPDATE finance.accounts SET balance_minor = balance_minor + p_amount_minor WHERE id = v_dst;
    END IF;

    INSERT INTO finance.gift_credit_events (
        gift_credit_id, request_id, event_kind, actor_person_id,
        amount_minor, remaining_after_minor, journal_entry_id
    ) VALUES (
        created.id, request_key, v_event_kind, actor,
        created.amount_minor, created.remaining_minor, v_entry
    );

    RETURN finance.gift_credit_json(created);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.issue_gift_credit(subject uuid, request_key uuid, p_recipient_person_id bigint, p_recipient_verified boolean, p_amount_minor bigint, p_discount_minor bigint, p_currency text, p_eligible_store_ids bigint[]) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.issue_gift_credit(subject uuid, request_key uuid, p_recipient_person_id bigint, p_recipient_verified boolean, p_amount_minor bigint, p_discount_minor bigint, p_currency text, p_eligible_store_ids bigint[]) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.verify_gift_credit_recipient(subject uuid, p_gift_credit_id bigint, request_key uuid, p_recipient_person_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    actor bigint;
    is_operator boolean := false;
    rec finance.gift_credits%ROWTYPE;
    v_src bigint;
    v_dst bigint;
    v_src_bal bigint;
    v_dst_bal bigint;
    v_entry bigint;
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

    v_src := finance.ensure_account('customer', rec.payer_person_id, 'available', rec.currency);
    v_dst := finance.ensure_account('platform', 0, 'escrow', rec.currency);
    PERFORM id FROM finance.accounts WHERE id IN (v_src, v_dst) ORDER BY id FOR UPDATE;
    SELECT balance_minor INTO v_src_bal FROM finance.accounts WHERE id = v_src;
    SELECT balance_minor INTO v_dst_bal FROM finance.accounts WHERE id = v_dst;
    IF v_src_bal < rec.amount_minor OR (v_dst_bal::numeric + rec.amount_minor) > 9007199254740991 THEN
        RETURN '409'::jsonb;
    END IF;

    v_entry := finance.next_entry(
        'gift_credit_issue:' || rec.id::text,
        'gift_credit_issue',
        rec.id,
        rec.currency,
        rec.amount_minor
    );
    INSERT INTO finance.postings(entry_id, account_id, amount_minor)
    VALUES (v_entry, v_src, -rec.amount_minor), (v_entry, v_dst, rec.amount_minor);
    UPDATE finance.accounts SET balance_minor = balance_minor - rec.amount_minor WHERE id = v_src;
    UPDATE finance.accounts SET balance_minor = balance_minor + rec.amount_minor WHERE id = v_dst;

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
        amount_minor, remaining_after_minor, journal_entry_id
    ) VALUES (
        rec.id, request_key, 'recipient_verified', actor,
        rec.amount_minor, rec.remaining_minor, v_entry
    );

    RETURN finance.gift_credit_json(rec);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.verify_gift_credit_recipient(subject uuid, p_gift_credit_id bigint, request_key uuid, p_recipient_person_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.verify_gift_credit_recipient(subject uuid, p_gift_credit_id bigint, request_key uuid, p_recipient_person_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.redeem_gift_credit(subject uuid, p_gift_credit_id bigint, request_key uuid, p_amount_minor bigint, p_store_id bigint, p_order_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    actor bigint;
    is_operator boolean := false;
    rec finance.gift_credits%ROWTYPE;
    prior_event finance.gift_credit_events%ROWTYPE;
    v_remaining bigint;
    v_next_state text;
    v_src bigint;
    v_dst bigint;
    v_src_bal bigint;
    v_entry bigint;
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

    v_src := finance.ensure_account('platform', 0, 'escrow', rec.currency);
    v_dst := finance.ensure_account('platform', 0, 'clearing', rec.currency);
    PERFORM id FROM finance.accounts WHERE id IN (v_src, v_dst) ORDER BY id FOR UPDATE;
    SELECT balance_minor INTO v_src_bal FROM finance.accounts WHERE id = v_src;
    IF v_src_bal < p_amount_minor THEN
        RETURN '409'::jsonb;
    END IF;

    v_entry := finance.next_entry(
        'gift_credit_redeem:' || rec.id::text || ':' || request_key::text,
        'gift_credit_redeem',
        rec.id,
        rec.currency,
        p_amount_minor
    );
    INSERT INTO finance.postings(entry_id, account_id, amount_minor)
    VALUES (v_entry, v_src, -p_amount_minor), (v_entry, v_dst, p_amount_minor);
    UPDATE finance.accounts SET balance_minor = balance_minor - p_amount_minor WHERE id = v_src;
    UPDATE finance.accounts SET balance_minor = balance_minor + p_amount_minor WHERE id = v_dst;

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
        amount_minor, remaining_after_minor, store_id, order_id, journal_entry_id
    ) VALUES (
        rec.id, request_key, 'redeemed', actor,
        p_amount_minor, v_remaining, p_store_id, p_order_id, v_entry
    );

    RETURN finance.gift_credit_json(rec);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.redeem_gift_credit(subject uuid, p_gift_credit_id bigint, request_key uuid, p_amount_minor bigint, p_store_id bigint, p_order_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.redeem_gift_credit(subject uuid, p_gift_credit_id bigint, request_key uuid, p_amount_minor bigint, p_store_id bigint, p_order_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.cancel_gift_credit(subject uuid, p_gift_credit_id bigint, request_key uuid, p_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    actor bigint;
    is_operator boolean := false;
    rec finance.gift_credits%ROWTYPE;
    v_reason text;
    v_src bigint;
    v_dst bigint;
    v_src_bal bigint;
    v_dst_bal bigint;
    v_entry bigint;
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
        IF rec.payer_debited THEN
            v_src := finance.ensure_account('platform', 0, 'escrow', rec.currency);
            v_dst := finance.ensure_account('customer', rec.payer_person_id, 'available', rec.currency);
            PERFORM id FROM finance.accounts WHERE id IN (v_src, v_dst) ORDER BY id FOR UPDATE;
            SELECT balance_minor INTO v_src_bal FROM finance.accounts WHERE id = v_src;
            SELECT balance_minor INTO v_dst_bal FROM finance.accounts WHERE id = v_dst;
            IF v_src_bal < rec.amount_minor OR (v_dst_bal::numeric + rec.amount_minor) > 9007199254740991 THEN
                RETURN '409'::jsonb;
            END IF;
            v_entry := finance.next_entry(
                'gift_credit_refund:' || rec.id::text,
                'gift_credit_refund',
                rec.id,
                rec.currency,
                rec.amount_minor
            );
            INSERT INTO finance.postings(entry_id, account_id, amount_minor)
            VALUES (v_entry, v_src, -rec.amount_minor), (v_entry, v_dst, rec.amount_minor);
            UPDATE finance.accounts SET balance_minor = balance_minor - rec.amount_minor WHERE id = v_src;
            UPDATE finance.accounts SET balance_minor = balance_minor + rec.amount_minor WHERE id = v_dst;
        END IF;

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
            amount_minor, remaining_after_minor, reason, journal_entry_id
        ) VALUES (
            rec.id, request_key, 'cancelled_full_refund', actor,
            rec.amount_minor, 0, v_reason, v_entry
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
            amount_minor, remaining_after_minor, reason, journal_entry_id
        ) VALUES (
            rec.id, request_key, 'exceptional_review_opened', actor,
            rec.remaining_minor, rec.remaining_minor, v_reason, NULL
        );
    END IF;

    RETURN finance.gift_credit_json(rec);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.cancel_gift_credit(subject uuid, p_gift_credit_id bigint, request_key uuid, p_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.cancel_gift_credit(subject uuid, p_gift_credit_id bigint, request_key uuid, p_reason text) TO scope_runtime;
