-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.release_cancellation_effect(subject uuid,target_order bigint) RETURNS text
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE o commerce.orders%ROWTYPE; effect text; released bigint; authorized boolean;
BEGIN
 SELECT * INTO o FROM commerce.orders WHERE id=target_order FOR UPDATE;
 IF NOT FOUND OR o.status NOT IN ('cancelled','rejected') THEN
   RAISE EXCEPTION 'Cancellation state required' USING ERRCODE='23514';
 END IF;
 IF o.status='rejected' AND commerce.store_order_actor(subject,o.store_id) IS NOT NULL THEN
  authorized:=true;
 ELSE
 SELECT EXISTS (SELECT FROM identity.identity_links l WHERE l.provider_subject=subject AND
   (l.person_id=o.customer_person_id OR EXISTS (
     SELECT FROM merchants.store_owners so JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
     JOIN identity.store_access_grants g ON g.store_id=so.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
     WHERE so.store_id=o.store_id AND m.person_id=l.person_id)
    OR EXISTS (SELECT FROM operators.operators op WHERE op.person_id=l.person_id AND op.state='active')))
 INTO authorized;
 END IF;
 IF NOT authorized THEN RAISE EXCEPTION 'Cancellation actor unauthorized' USING ERRCODE='42501'; END IF;
 -- Replays verify the original release instead of posting a second entry.
 IF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_release:'||o.id::text) THEN
   IF finance.cancellation_hold_evidence(o.id)
      AND (CASE WHEN EXISTS (SELECT FROM finance.order_tender_splits WHERE order_id=o.id)
        THEN finance.mixed_wallet_release_evidence(o.id)
        ELSE finance.wallet_order_transfer_evidence(o.id,true) END)
      AND NOT EXISTS (SELECT FROM finance.cod_custody WHERE order_id=o.id)
      AND NOT EXISTS (SELECT FROM finance.cod_reservations WHERE order_id=o.id AND state='collected')
      AND NOT EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_settle:'||o.id::text
        OR (reference_id=o.id AND reference_type IN ('order_settle','cod_collect','cod_handover')))
   THEN RETURN 'released'; END IF;
   RAISE EXCEPTION 'Invalid cancellation release evidence' USING ERRCODE='23514';
 END IF;
 effect:=finance.order_cancellation_effect(o.id);
 IF effect='unpaid' THEN RETURN 'unpaid'; END IF;
 IF effect<>'held' THEN RETURN 'review'; END IF;
 released:=finance.release_order_hold(subject,o.id);
 IF released IS NULL OR released<=0 OR NOT (CASE
   WHEN EXISTS (SELECT FROM finance.order_tender_splits WHERE order_id=o.id)
     THEN finance.mixed_wallet_release_evidence(o.id)
   ELSE finance.wallet_order_transfer_evidence(o.id,true) END)
 THEN RAISE EXCEPTION 'Cancellation hold release failed' USING ERRCODE='23514'; END IF;
 RETURN 'released';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.release_cancellation_effect(subject uuid,target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.release_order_hold(subject uuid, target_order bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    ord commerce.orders%ROWTYPE;
    authorized boolean;
    idem_key text;
    existing_id bigint;
    escrow_acc bigint;
    cust_acc bigint;
    new_entry_id bigint;
    held_minor bigint;
BEGIN
    SELECT o.* INTO ord FROM commerce.orders o WHERE o.id = target_order FOR UPDATE OF o;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF ord.status='rejected' AND commerce.store_order_actor(subject,ord.store_id) IS NOT NULL THEN
        authorized:=true;
    ELSE
    SELECT (
        EXISTS (
            SELECT 1 FROM identity.identity_links l
            WHERE l.person_id = ord.customer_person_id AND l.provider_subject = subject
        ) OR EXISTS (
            SELECT 1 FROM merchants.store_owners so
            JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
            JOIN identity.identity_links l ON l.person_id = m.person_id
            JOIN identity.store_access_grants g ON g.store_id = so.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
            WHERE so.store_id = ord.store_id AND l.provider_subject = subject
        ) OR EXISTS (
            SELECT 1 FROM identity.identity_links l
            JOIN operators.operators op ON op.person_id = l.person_id
            WHERE l.provider_subject = subject AND op.state = 'active'
        )
    ) INTO authorized;
    END IF;
    IF NOT authorized THEN RETURN 0; END IF;

    idem_key := 'order_release:' || target_order::text;
    SELECT id INTO existing_id FROM finance.journal_entries WHERE idempotency_key = idem_key;
    IF FOUND THEN RETURN existing_id; END IF;

    IF ord.status NOT IN ('cancelled', 'rejected') OR
       NOT EXISTS (SELECT 1 FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text) OR
       EXISTS (SELECT 1 FROM finance.journal_entries WHERE idempotency_key = 'order_settle:' || target_order::text) THEN
        RETURN -1;
    END IF;

    held_minor := finance.order_item_held_minor(target_order);
    IF held_minor IS NULL OR held_minor<=0 THEN RETURN -1; END IF;
    escrow_acc := finance.ensure_account('platform', 0, 'escrow', ord.currency);
    cust_acc := finance.ensure_account('customer', ord.customer_person_id, 'available', ord.currency);

    PERFORM id FROM finance.accounts WHERE id IN (escrow_acc, cust_acc) ORDER BY id FOR UPDATE;

    new_entry_id := finance.next_entry(idem_key, 'order_release', target_order, ord.currency, held_minor);
    INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
        (new_entry_id, escrow_acc, -held_minor),
        (new_entry_id, cust_acc, held_minor);

    UPDATE finance.accounts SET balance_minor = balance_minor - held_minor WHERE id = escrow_acc;
    UPDATE finance.accounts SET balance_minor = balance_minor + held_minor WHERE id = cust_acc;

    RETURN new_entry_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.release_order_hold(subject uuid, target_order bigint) FROM PUBLIC;
