-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION finance.hold_mixed_order_payment(subject uuid, target_order bigint, request_key uuid, expected_revision bigint, expected_amount bigint, expected_currency text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE ord commerce.orders%ROWTYPE; split finance.order_tender_splits%ROWTYPE;
  attempt finance.order_payment_attempts%ROWTYPE; person bigint; customer_acc bigint; escrow_acc bigint;
  balance bigint; entry bigint;
BEGIN
  IF subject IS NULL OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
    OR target_order IS NULL OR expected_revision IS NULL OR expected_revision<1
    OR expected_amount IS NULL OR expected_amount NOT BETWEEN 1 AND 9007199254740991
    OR expected_currency IS NULL OR expected_currency !~ '^[A-Z]{3}$' THEN RETURN -1; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:order-payment:'||request_key::text,0));
  SELECT p.id INTO person FROM identity.people p JOIN identity.identity_links l ON l.person_id=p.id
    WHERE l.provider_subject=subject FOR KEY SHARE OF p;
  IF NOT FOUND THEN RETURN 0; END IF;
  SELECT * INTO ord FROM commerce.orders WHERE id=target_order AND customer_person_id=person FOR UPDATE;
  IF NOT FOUND THEN RETURN 0; END IF;
  PERFORM 1 FROM identity.identity_links WHERE provider_subject=subject AND person_id=person FOR SHARE;
  IF NOT FOUND THEN RETURN 0; END IF;
  SELECT * INTO split FROM finance.order_tender_splits WHERE order_id=target_order;
  IF NOT FOUND OR split.currency<>ord.currency OR split.wallet_minor::numeric+split.cash_minor<>ord.total_minor
    OR ord.total_minor<>expected_amount OR ord.currency<>expected_currency
    OR ord.status IN ('cancelled','rejected') THEN RETURN -1; END IF;
  SELECT * INTO attempt FROM finance.order_payment_attempts WHERE request_id=hold_mixed_order_payment.request_key;
  IF FOUND THEN
    IF attempt.order_id<>target_order OR attempt.customer_person_id<>person
      OR attempt.order_revision<>expected_revision OR attempt.amount_minor<>expected_amount
      OR attempt.currency<>expected_currency OR NOT finance.mixed_wallet_held(target_order)
      OR EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_settle:'||target_order::text)
    THEN RETURN -1; END IF;
    RETURN attempt.hold_entry_id;
  END IF;
  IF ord.revision<>expected_revision OR ord.status NOT IN ('pending','accepted','ready')
    OR EXISTS (SELECT FROM finance.order_payment_attempts WHERE order_id=target_order)
    OR EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key IN
      ('order_hold:'||target_order::text,'order_release:'||target_order::text,'order_settle:'||target_order::text))
  THEN RETURN -1; END IF;
  customer_acc:=finance.ensure_account('customer',person,'available',ord.currency);
  escrow_acc:=finance.ensure_account('platform',0,'escrow',ord.currency);
  PERFORM id FROM finance.accounts WHERE id IN (customer_acc,escrow_acc) ORDER BY id FOR UPDATE;
  SELECT balance_minor INTO balance FROM finance.accounts WHERE id=customer_acc;
  IF balance<split.wallet_minor THEN RETURN -3; END IF;
  entry:=finance.next_entry('order_hold:'||target_order::text,'order_hold',target_order,ord.currency,split.wallet_minor);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES
    (entry,customer_acc,-split.wallet_minor),(entry,escrow_acc,split.wallet_minor);
  UPDATE finance.accounts SET balance_minor=balance_minor-split.wallet_minor WHERE id=customer_acc;
  UPDATE finance.accounts SET balance_minor=balance_minor+split.wallet_minor WHERE id=escrow_acc;
  INSERT INTO finance.order_payment_attempts(request_id,order_id,customer_person_id,order_revision,amount_minor,currency,hold_entry_id)
    VALUES(request_key,target_order,person,expected_revision,expected_amount,expected_currency,entry);
  RETURN entry;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.hold_mixed_order_payment(subject uuid, target_order bigint, request_key uuid, expected_revision bigint, expected_amount bigint, expected_currency text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.hold_order_payment(subject uuid, target_order bigint, request_key uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    ord commerce.orders%ROWTYPE;
    idem_key text;
    existing_id bigint;
    cust_acc bigint;
    escrow_acc bigint;
    cust_bal bigint;
    new_entry_id bigint;
BEGIN
    SELECT o.* INTO ord
    FROM commerce.orders o
    JOIN identity.identity_links l ON l.person_id = o.customer_person_id AND l.provider_subject = subject
    WHERE o.id = target_order
    FOR UPDATE OF o;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF EXISTS (SELECT FROM finance.order_tenders WHERE order_id=target_order AND mode='mixed')
    THEN RETURN -1; END IF;

    idem_key := 'order_hold:' || target_order::text;
    SELECT id INTO existing_id FROM finance.journal_entries WHERE idempotency_key = idem_key;
    IF FOUND THEN
        -- A historical hold is not an active hold after release or settlement.
        -- The order lock serializes this decision with cancellation and settlement.
        IF ord.status IN ('cancelled','rejected') OR EXISTS (
            SELECT FROM finance.journal_entries
            WHERE idempotency_key IN ('order_release:' || target_order::text,
                                      'order_settle:' || target_order::text)
        ) THEN RETURN -1; END IF;
        RETURN existing_id;
    END IF;

    IF EXISTS (SELECT FROM finance.order_tenders WHERE order_id=target_order AND mode='cash') OR
       EXISTS (SELECT FROM finance.order_commission_terms t JOIN finance.store_agreement_versions v
               ON v.id=t.agreement_version_id WHERE t.order_id=target_order AND v.payment_mode='cash')
    THEN RETURN -1; END IF;
    IF ord.total_minor = 0 OR NOT EXISTS (SELECT FROM finance.order_commission_terms WHERE order_id = target_order) OR
       ord.status NOT IN ('pending', 'accepted', 'ready') THEN
        RETURN -1;
    END IF;

    cust_acc := finance.ensure_account('customer', ord.customer_person_id, 'available', ord.currency);
    escrow_acc := finance.ensure_account('platform', 0, 'escrow', ord.currency);

    PERFORM id FROM finance.accounts WHERE id IN (cust_acc, escrow_acc) ORDER BY id FOR UPDATE;

    SELECT balance_minor INTO cust_bal FROM finance.accounts WHERE id = cust_acc;
    IF cust_bal < ord.total_minor THEN
        RETURN -3;
    END IF;

    new_entry_id := finance.next_entry(idem_key, 'order_hold', target_order, ord.currency, ord.total_minor);
    INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
        (new_entry_id, cust_acc, -ord.total_minor),
        (new_entry_id, escrow_acc, ord.total_minor);

    UPDATE finance.accounts SET balance_minor = balance_minor - ord.total_minor WHERE id = cust_acc;
    UPDATE finance.accounts SET balance_minor = balance_minor + ord.total_minor WHERE id = escrow_acc;

    RETURN new_entry_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.hold_order_payment(subject uuid, target_order bigint, request_key uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.hold_order_payment_fenced(subject uuid, target_order bigint, request_key uuid, expected_revision bigint, expected_amount bigint, expected_currency text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE o commerce.orders%ROWTYPE; a finance.order_payment_attempts%ROWTYPE; h finance.journal_entries%ROWTYPE;
  linked_person bigint; entry_id bigint;
BEGIN
  IF subject IS NULL OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
    OR target_order IS NULL OR target_order NOT BETWEEN 1 AND 9007199254740991
    OR expected_revision IS NULL OR expected_revision<1 OR expected_amount IS NULL
    OR expected_amount NOT BETWEEN 1 AND 9007199254740991 OR expected_currency IS NULL
    OR expected_currency !~ '^[A-Z]{3}$' THEN RETURN -1; END IF;
  -- Serialize the identity across orders before taking the order lock.
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:order-payment:'||request_key::text,0));
  -- Checkout locks the Person before reading an existing order. The attempt's
  -- foreign key also needs a Person KEY SHARE lock. Take it before the order
  -- to prevent a checkout replay and payment from waiting on each other.
  SELECT p.id INTO linked_person FROM identity.people p JOIN identity.identity_links l ON l.person_id=p.id
    WHERE l.provider_subject=subject FOR KEY SHARE OF p;
  IF NOT FOUND THEN RETURN 0; END IF;
  SELECT ord.* INTO o FROM commerce.orders ord JOIN identity.identity_links l
    ON l.person_id=ord.customer_person_id AND l.provider_subject=subject
    WHERE ord.id=target_order AND ord.customer_person_id=linked_person FOR UPDATE OF ord;
  IF NOT FOUND THEN RETURN 0; END IF;
  -- Match the order-then-identity lock order used by settlement. Recheck
  -- ownership after locking, so a concurrent revocation cannot authorize a debit.
  PERFORM 1 FROM identity.identity_links l WHERE l.provider_subject=subject
    AND l.person_id=o.customer_person_id FOR SHARE OF l;
  IF NOT FOUND THEN RETURN 0; END IF;
  IF EXISTS (SELECT FROM finance.order_tender_splits WHERE order_id=target_order) THEN
    RETURN finance.hold_mixed_order_payment(subject,target_order,request_key,expected_revision,expected_amount,expected_currency);
  END IF;
  SELECT * INTO a FROM finance.order_payment_attempts WHERE request_id=request_key;
  IF FOUND THEN
    IF a.order_id<>o.id OR a.customer_person_id<>o.customer_person_id OR a.order_revision<>expected_revision
      OR a.amount_minor<>expected_amount OR a.currency<>expected_currency OR o.total_minor<>a.amount_minor
      OR o.currency<>a.currency OR o.status IN ('cancelled','rejected') THEN RETURN -1; END IF;
    SELECT * INTO h FROM finance.journal_entries WHERE id=a.hold_entry_id;
    IF NOT FOUND OR h.idempotency_key<>'order_hold:'||o.id::text OR h.reference_type<>'order_hold'
      OR h.reference_id<>o.id OR h.currency<>a.currency OR h.amount_minor<>a.amount_minor OR EXISTS (
        SELECT FROM finance.journal_entries WHERE idempotency_key IN ('order_release:'||o.id::text,'order_settle:'||o.id::text))
    THEN RETURN -1; END IF;
    RETURN h.id;
  END IF;
  IF o.revision<>expected_revision OR o.total_minor<>expected_amount OR o.currency<>expected_currency
    OR EXISTS (SELECT FROM finance.order_payment_attempts WHERE order_id=o.id)
    OR EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key IN
      ('order_hold:'||o.id::text,'order_release:'||o.id::text,'order_settle:'||o.id::text)) THEN RETURN -1; END IF;
  -- The existing owner-only implementation preserves tender, account lock,
  -- balance and posting rules. It is inaccessible to the runtime role.
  entry_id:=finance.hold_order_payment(subject,o.id,request_key);
  IF entry_id<=0 THEN RETURN entry_id; END IF;
  INSERT INTO finance.order_payment_attempts(request_id,order_id,customer_person_id,order_revision,amount_minor,currency,hold_entry_id)
    VALUES (request_key,o.id,o.customer_person_id,expected_revision,expected_amount,expected_currency,entry_id);
  RETURN entry_id;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.hold_order_payment_fenced(subject uuid, target_order bigint, request_key uuid, expected_revision bigint, expected_amount bigint, expected_currency text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.hold_order_payment_fenced(subject uuid, target_order bigint, request_key uuid, expected_revision bigint, expected_amount bigint, expected_currency text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.mixed_wallet_held(target_order bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
  SELECT finance.mixed_wallet_hold_evidence(target_order) AND NOT EXISTS (
    SELECT FROM finance.journal_entries WHERE idempotency_key='order_release:'||target_order::text);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.mixed_wallet_held(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.mixed_wallet_hold_evidence(target_order bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
  SELECT EXISTS (
    SELECT FROM finance.order_tender_splits s
    JOIN commerce.orders o ON o.id=s.order_id
    JOIN finance.journal_entries h ON h.idempotency_key='order_hold:'||o.id::text
      AND h.reference_type='order_hold' AND h.reference_id=o.id
      AND h.currency=s.currency AND h.amount_minor=s.wallet_minor
    WHERE s.order_id=target_order AND s.currency=o.currency
      AND s.wallet_minor::numeric+s.cash_minor=o.total_minor
      AND (SELECT count(*) FROM finance.postings p WHERE p.entry_id=h.id)=2
      AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
        WHERE p.entry_id=h.id AND p.amount_minor=-s.wallet_minor AND a.owner_type='customer'
          AND a.owner_id=o.customer_person_id AND a.account_kind='available' AND a.currency=o.currency)
      AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
        WHERE p.entry_id=h.id AND p.amount_minor=s.wallet_minor AND a.owner_type='platform'
          AND a.owner_id=0 AND a.account_kind='escrow' AND a.currency=o.currency)
  );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.mixed_wallet_hold_evidence(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.mixed_wallet_release_evidence(target_order bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
  SELECT finance.mixed_wallet_hold_evidence(target_order) AND EXISTS (
    SELECT FROM finance.order_tender_splits t JOIN commerce.orders o ON o.id=t.order_id
    JOIN finance.journal_entries e ON e.idempotency_key='order_release:'||o.id::text
      AND e.reference_type='order_release' AND e.reference_id=o.id AND e.currency=o.currency
      AND e.amount_minor=t.wallet_minor
    WHERE t.order_id=target_order AND (SELECT count(*) FROM finance.postings WHERE entry_id=e.id)=2
      AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
        WHERE p.entry_id=e.id AND p.amount_minor=t.wallet_minor AND a.owner_type='customer'
          AND a.owner_id=o.customer_person_id AND a.account_kind='available' AND a.currency=o.currency)
      AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
        WHERE p.entry_id=e.id AND p.amount_minor=-t.wallet_minor AND a.owner_type='platform'
          AND a.owner_id=0 AND a.account_kind='escrow' AND a.currency=o.currency)
  );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.mixed_wallet_release_evidence(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.release_if_held(subject uuid, target_order bigint) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF EXISTS (SELECT FROM finance.journal_entries
               WHERE idempotency_key = 'order_hold:' || target_order::text) THEN
        IF COALESCE(finance.release_order_hold(subject, target_order), 0) <= 0 THEN
            RAISE EXCEPTION 'Order hold release failed';
        END IF;
    END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.release_if_held(subject uuid, target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.release_order_hold(subject uuid, target_order bigint) RETURNS bigint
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
    IF NOT authorized THEN RETURN 0; END IF;

    idem_key := 'order_release:' || target_order::text;
    SELECT id INTO existing_id FROM finance.journal_entries WHERE idempotency_key = idem_key;
    IF FOUND THEN RETURN existing_id; END IF;

    IF ord.status NOT IN ('cancelled', 'rejected') OR
       NOT EXISTS (SELECT 1 FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text) OR
       EXISTS (SELECT 1 FROM finance.journal_entries WHERE idempotency_key = 'order_settle:' || target_order::text) THEN
        RETURN -1;
    END IF;

    held_minor := ord.total_minor;
    IF EXISTS (SELECT FROM finance.order_tender_splits WHERE order_id=target_order) THEN
        IF NOT finance.mixed_wallet_held(target_order) THEN RETURN -1; END IF;
        SELECT wallet_minor INTO held_minor FROM finance.order_tender_splits WHERE order_id=target_order;
    END IF;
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
GRANT ALL ON FUNCTION finance.release_order_hold(subject uuid, target_order bigint) TO scope_runtime;
