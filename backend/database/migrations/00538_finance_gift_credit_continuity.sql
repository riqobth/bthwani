-- +goose Up
-- Drain gift-credit writers before upgrading. Transactions that have not yet
-- accessed these tables cannot be fenced by the table locks alone.
LOCK TABLE finance.gift_credits, finance.gift_credit_events IN ACCESS EXCLUSIVE MODE;

-- +goose StatementBegin
CREATE FUNCTION finance.assert_gift_credit_ledger_continuity() RETURNS void
    LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
DECLARE
    g finance.gift_credits%ROWTYPE;
    e finance.gift_credit_events%ROWTYPE;
    j finance.journal_entries%ROWTYPE;
    expected_state text;
    funded boolean;
    remaining bigint;
    expected_type text;
    expected_key text;
    expected_amount bigint;
    source_type text;
    source_id bigint;
    source_kind text;
    destination_type text;
    destination_id bigint;
    destination_kind text;
    seen_entries bigint[];
    orphan_id bigint;
    posting_count bigint;
    source_count bigint;
    destination_count bigint;
BEGIN
    SELECT je.id INTO orphan_id FROM finance.journal_entries je
    LEFT JOIN finance.gift_credit_events ev ON ev.journal_entry_id = je.id AND ev.gift_credit_id = je.reference_id
    WHERE je.reference_type IN ('gift_credit_issue', 'gift_credit_redeem', 'gift_credit_refund') AND ev.id IS NULL
    LIMIT 1;
    IF FOUND THEN
        RAISE EXCEPTION 'Gift journal entry % has no matching event; reconcile before upgrading', orphan_id
            USING ERRCODE = '23514';
    END IF;

    FOR g IN SELECT * FROM finance.gift_credits ORDER BY id LOOP
        expected_state := NULL;
        funded := false;
        remaining := g.amount_minor;
        seen_entries := ARRAY[]::bigint[];
        FOR e IN SELECT * FROM finance.gift_credit_events
                 WHERE gift_credit_id = g.id ORDER BY id LOOP
            expected_type := NULL;
            expected_key := NULL;
            expected_amount := NULL;
            IF expected_state IS NULL AND e.event_kind IN ('issued_pending', 'issued_active')
               AND e.request_id = g.request_id AND e.actor_person_id = g.payer_person_id
               AND e.amount_minor = g.amount_minor AND e.remaining_after_minor = g.amount_minor THEN
                IF e.event_kind = 'issued_active' THEN
                    expected_state := 'active';
                    funded := true;
                    expected_type := 'gift_credit_issue';
                    expected_key := 'gift_credit_issue:' || g.id;
                    expected_amount := g.amount_minor;
                ELSE
                    expected_state := 'pending_recipient_verification';
                END IF;
            ELSIF expected_state = 'pending_recipient_verification' AND e.event_kind = 'recipient_verified'
               AND e.amount_minor = g.amount_minor AND e.remaining_after_minor = g.amount_minor THEN
                expected_state := 'active';
                funded := true;
                expected_type := 'gift_credit_issue';
                expected_key := 'gift_credit_issue:' || g.id;
                expected_amount := g.amount_minor;
            ELSIF expected_state IN ('active', 'partially_redeemed') AND e.event_kind = 'redeemed'
               AND e.amount_minor <= remaining AND e.remaining_after_minor = remaining - e.amount_minor THEN
                remaining := remaining - e.amount_minor;
                expected_state := CASE WHEN remaining = 0 THEN 'fully_redeemed' ELSE 'partially_redeemed' END;
                expected_type := 'gift_credit_redeem';
                expected_key := 'gift_credit_redeem:' || g.id || ':' || e.request_id;
                expected_amount := e.amount_minor;
            ELSIF expected_state IN ('active', 'pending_recipient_verification')
               AND e.event_kind = 'cancelled_full_refund' AND e.amount_minor = g.amount_minor
               AND e.remaining_after_minor = 0 THEN
                expected_state := 'cancelled';
                remaining := 0;
                IF funded THEN
                    expected_type := 'gift_credit_refund';
                    expected_key := 'gift_credit_refund:' || g.id;
                    expected_amount := g.amount_minor;
                END IF;
            ELSIF expected_state = 'partially_redeemed' AND e.event_kind = 'exceptional_review_opened'
               AND e.amount_minor = remaining AND e.remaining_after_minor = remaining THEN
                expected_state := 'exceptional_review';
            ELSE
                RAISE EXCEPTION 'Gift credit % has inconsistent event history; reconcile before upgrading', g.id
                    USING ERRCODE = '23514';
            END IF;

            IF expected_type IS NULL THEN
                IF e.journal_entry_id IS NOT NULL THEN
                    RAISE EXCEPTION 'Gift credit % has unexpected journal evidence; reconcile before upgrading', g.id
                        USING ERRCODE = '23514';
                END IF;
            ELSE
                IF e.journal_entry_id IS NULL OR e.journal_entry_id = ANY(seen_entries) THEN
                    RAISE EXCEPTION 'Gift credit % lacks unique journal evidence; reconcile before upgrading', g.id
                        USING ERRCODE = '23514';
                END IF;
                SELECT * INTO j FROM finance.journal_entries WHERE id = e.journal_entry_id;
                IF NOT FOUND OR j.reference_type IS DISTINCT FROM expected_type OR j.reference_id IS DISTINCT FROM g.id
                   OR j.currency IS DISTINCT FROM g.currency OR j.amount_minor IS DISTINCT FROM expected_amount
                   OR j.idempotency_key IS DISTINCT FROM expected_key THEN
                    RAISE EXCEPTION 'Gift credit % has mismatched journal evidence; reconcile before upgrading', g.id
                        USING ERRCODE = '23514';
                END IF;
                IF expected_type = 'gift_credit_issue' THEN
                    source_type := 'customer'; source_id := g.payer_person_id; source_kind := 'available';
                    destination_type := 'platform'; destination_id := 0; destination_kind := 'escrow';
                ELSE
                    source_type := 'platform'; source_id := 0; source_kind := 'escrow';
                    IF expected_type = 'gift_credit_refund' THEN
                        destination_type := 'customer'; destination_id := g.payer_person_id; destination_kind := 'available';
                    ELSE
                        destination_type := 'platform'; destination_id := 0; destination_kind := 'clearing';
                    END IF;
                END IF;
                SELECT count(*),
                    count(*) FILTER (WHERE a.owner_type = source_type AND a.owner_id = source_id
                        AND a.account_kind = source_kind AND a.currency = g.currency AND p.amount_minor = -expected_amount),
                    count(*) FILTER (WHERE a.owner_type = destination_type AND a.owner_id = destination_id
                        AND a.account_kind = destination_kind AND a.currency = g.currency AND p.amount_minor = expected_amount)
                INTO posting_count, source_count, destination_count
                FROM finance.postings p JOIN finance.accounts a ON a.id = p.account_id WHERE p.entry_id = j.id;
                IF posting_count <> 2 OR source_count <> 1 OR destination_count <> 1 THEN
                    RAISE EXCEPTION 'Gift credit % has mismatched account postings; reconcile before upgrading', g.id
                        USING ERRCODE = '23514';
                END IF;
                seen_entries := array_append(seen_entries, j.id);
            END IF;
        END LOOP;
        IF expected_state IS DISTINCT FROM g.state OR remaining IS DISTINCT FROM g.remaining_minor
           OR g.payer_debited IS DISTINCT FROM (funded AND expected_state <> 'cancelled')
           OR g.recipient_verified IS DISTINCT FROM funded
           OR (funded AND g.recipient_person_id IS NULL) THEN
            RAISE EXCEPTION 'Gift credit % has inconsistent state; reconcile before upgrading', g.id
                USING ERRCODE = '23514';
        END IF;
    END LOOP;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.assert_gift_credit_ledger_continuity() FROM PUBLIC;

SELECT finance.assert_gift_credit_ledger_continuity();
