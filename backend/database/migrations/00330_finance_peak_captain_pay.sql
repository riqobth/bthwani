-- +goose Up
SET LOCAL check_function_bodies = off;

-- Decision #272: Allow synthetic Captain pay capture and confirmation to recognize
-- peak-hour Operator assignments (`operator_assign_peak`) alongside normal `claim`.

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.capture_captain_pay_event() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    policy bigint;
    order_currency text;
    assigned_captain bigint;
BEGIN
    IF NEW.action IN ('claim', 'operator_assign_peak') THEN
        SELECT o.currency INTO order_currency FROM commerce.orders o
            JOIN finance.order_commission_terms t ON t.order_id = o.id
            JOIN finance.store_agreement_versions v ON v.id = t.agreement_version_id AND v.scope = 'synthetic_preview'
            WHERE o.id = NEW.order_id AND o.delivery_source = 'bthwani';
        IF FOUND THEN
            SELECT d.captain_id INTO assigned_captain FROM fulfillment.deliveries d
            WHERE d.order_id = NEW.order_id
              AND d.stage = 'assigned'
              AND d.captain_id IS NOT NULL
              AND (NEW.action <> 'claim' OR d.captain_id = NEW.actor_id);
            IF NOT FOUND THEN
                RAISE EXCEPTION 'Captain assignment evidence required' USING ERRCODE = '23514';
            END IF;
            SELECT p.version INTO policy FROM finance.synthetic_captain_pay_policies p
                WHERE p.currency = order_currency ORDER BY p.version DESC LIMIT 1;
            IF NOT FOUND THEN RAISE EXCEPTION 'Captain pay policy required' USING ERRCODE = '23514'; END IF;
            INSERT INTO finance.synthetic_captain_pay_assignments(order_id, assignment_revision, captain_id, policy_version)
                VALUES (NEW.order_id, NEW.revision, assigned_captain, policy);
        END IF;
    ELSIF NEW.action = 'receive' THEN
        PERFORM finance.confirm_captain_earnings(NEW.order_id);
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.capture_captain_pay_event() FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.confirm_captain_earnings(target bigint) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    a finance.synthetic_captain_pay_assignments%ROWTYPE;
    p finance.synthetic_captain_pay_policies%ROWTYPE;
    src bigint;
    dst bigint;
    entry bigint;
    src_balance bigint;
    dst_balance bigint;
    ord commerce.orders%ROWTYPE;
    payment_source text;
BEGIN
    SELECT * INTO ord FROM commerce.orders WHERE id = target FOR UPDATE;
    IF NOT FOUND OR ord.status <> 'completed' OR ord.delivery_source IS DISTINCT FROM 'bthwani'
       OR NOT EXISTS (SELECT FROM fulfillment.deliveries d WHERE d.order_id = target AND d.stage = 'delivered')
       OR finance.order_payment_source(target) IS NULL
       OR EXISTS (SELECT FROM finance.synthetic_captain_earnings WHERE order_id = target)
    THEN RETURN; END IF;
    SELECT x.* INTO a FROM finance.synthetic_captain_pay_assignments x
        JOIN fulfillment.deliveries d ON d.order_id = x.order_id AND d.captain_id = x.captain_id
        JOIN fulfillment.events e ON e.order_id = x.order_id AND e.revision = x.assignment_revision
            AND e.action IN ('claim', 'operator_assign_peak')
            AND (e.action <> 'claim' OR e.actor_id = d.captain_id)
        WHERE x.order_id = target AND e.revision = (
            SELECT max(c.revision) FROM fulfillment.events c
            WHERE c.order_id = target AND c.action IN ('claim', 'operator_assign_peak')
        );
    IF NOT FOUND THEN
        IF EXISTS (SELECT FROM finance.order_commission_terms t JOIN finance.store_agreement_versions v
            ON v.id = t.agreement_version_id AND v.scope = 'synthetic_preview' WHERE t.order_id = target) THEN
            RAISE EXCEPTION 'Current Captain assignment evidence required' USING ERRCODE = '23514';
        END IF;
        RETURN;
    END IF;
    payment_source := finance.order_payment_source(target);
    IF payment_source IS NULL THEN RETURN; END IF;
    IF NOT (CASE payment_source
        WHEN 'wallet' THEN finance.wallet_order_transfer_evidence(target, false)
        WHEN 'cash' THEN finance.cod_source_postings_evidence(target)
        WHEN 'mixed' THEN finance.mixed_wallet_hold_evidence(target) AND finance.cod_source_postings_evidence(target)
        ELSE false END) THEN
        RAISE EXCEPTION 'Verified payment postings required for Captain pay' USING ERRCODE = '23514';
    END IF;
    SELECT * INTO STRICT p FROM finance.synthetic_captain_pay_policies WHERE version = a.policy_version;
    IF p.currency <> ord.currency THEN RAISE EXCEPTION 'captain pay currency mismatch' USING ERRCODE = '23514'; END IF;
    src := finance.ensure_account('platform', 0, 'expense', p.currency);
    dst := finance.ensure_account('captain', a.captain_id, 'earned', p.currency);
    PERFORM id FROM finance.accounts WHERE id IN (src, dst) ORDER BY id FOR UPDATE;
    SELECT balance_minor INTO src_balance FROM finance.accounts WHERE id = src;
    SELECT balance_minor INTO dst_balance FROM finance.accounts WHERE id = dst;
    IF src_balance::numeric - p.amount_minor < -9007199254740991 OR dst_balance::numeric + p.amount_minor > 9007199254740991
    THEN RAISE EXCEPTION 'captain pay exceeds supported range' USING ERRCODE = '22003'; END IF;
    entry := finance.next_entry('captain_earn:' || target::text, 'captain_earn', target, p.currency, p.amount_minor);
    INSERT INTO finance.postings(entry_id, account_id, amount_minor) VALUES
        (entry, src, -p.amount_minor), (entry, dst, p.amount_minor);
    UPDATE finance.accounts SET balance_minor = balance_minor - p.amount_minor WHERE id = src;
    UPDATE finance.accounts SET balance_minor = balance_minor + p.amount_minor WHERE id = dst;
    INSERT INTO finance.synthetic_captain_earnings(order_id, assignment_revision, captain_id, entry_id)
        VALUES (target, a.assignment_revision, a.captain_id, entry);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.confirm_captain_earnings(target bigint) FROM PUBLIC;
