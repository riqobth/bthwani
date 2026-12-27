-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION finance.capture_preview_order_terms(target_order bigint) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE captured timestamptz := clock_timestamp();
BEGIN
    INSERT INTO finance.order_commission_terms
        (order_id, commission_bps, source, captured_at, agreement_version_id)
    SELECT o.id, coalesce(v.commission_bps,sc.commission_bps,500),
           CASE WHEN v.id IS NOT NULL THEN 'preview_agreement'
                WHEN sc.store_id IS NOT NULL THEN 'preview_configured'
                ELSE 'preview_default' END,
           captured, v.id
    FROM commerce.orders o
    CROSS JOIN LATERAL finance.checkout_agreement_at(o.store_id,o.currency,captured) selected
    LEFT JOIN finance.store_agreement_versions v ON v.id=selected.version_id
    LEFT JOIN finance.store_commissions sc ON sc.store_id=o.store_id
    WHERE o.id=target_order AND selected.payment_mode IS NOT NULL;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'No eligible agreement terms' USING ERRCODE='BT001';
    END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.capture_preview_order_terms(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.customer_checkout_payment_readiness(target_store bigint, curr text) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
    SELECT CASE
      WHEN curr IS NULL OR curr !~ '^[A-Z]{3}$' OR NOT EXISTS (
        SELECT FROM merchants.direct_stores WHERE id=target_store
      ) THEN NULL
      ELSE coalesce((SELECT payment_mode FROM finance.checkout_agreement_at(
        target_store,curr,statement_timestamp()
      )),'agreement_gap')
    END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.customer_checkout_payment_readiness(target_store bigint, curr text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.customer_checkout_payment_readiness(target_store bigint, curr text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.has_verified_order_payment(target_order bigint) RETURNS boolean
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT CASE finance.order_payment_source(target_order)
   WHEN 'wallet' THEN finance.wallet_order_transfer_evidence(target_order,false)
   WHEN 'cash' THEN finance.cod_source_postings_evidence(target_order)
   WHEN 'mixed' THEN finance.cod_source_postings_evidence(target_order)
   ELSE false END AND finance.order_settlement_postings_evidence(target_order);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.has_verified_order_payment(target_order bigint) FROM PUBLIC;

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
CREATE FUNCTION finance.merchant_store_payment_readiness(subject uuid, target_store bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
      'storeId',target_store,
      'gapCurrencies',coalesce((
        SELECT jsonb_agg(s.currency ORDER BY s.currency COLLATE "C")
        FROM (
          SELECT DISTINCT a.currency FROM finance.agreement_activations a
          WHERE a.store_id=target_store
        ) s
        WHERE finance.customer_checkout_payment_readiness(target_store,s.currency)='agreement_gap'
      ),'[]'::jsonb)
    )
    WHERE EXISTS (
      SELECT FROM merchants.store_owners o
      JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
      JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
      JOIN identity.store_access_grants g ON g.person_id=m.person_id
        AND g.store_id=o.store_id AND g.revoked_at IS NULL
      WHERE o.store_id=target_store
    ) AND EXISTS (SELECT FROM merchants.direct_stores WHERE id=target_store);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.merchant_store_payment_readiness(subject uuid, target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.merchant_store_payment_readiness(subject uuid, target_store bigint) TO scope_runtime;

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
CREATE FUNCTION finance.order_payment_source(target_order bigint) RETURNS text
    LANGUAGE plpgsql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    ord commerce.orders%ROWTYPE;
    cash_handed_over boolean;
    platform_collected boolean;
    has_hold boolean;
BEGIN
    SELECT * INTO ord FROM commerce.orders WHERE id=target_order;
    IF NOT FOUND OR ord.total_minor<=0 THEN RETURN NULL; END IF;
    IF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_release:' || target_order::text)
    THEN RETURN NULL; END IF;

    IF EXISTS (SELECT FROM finance.order_tender_splits WHERE order_id=target_order) THEN
        IF NOT finance.mixed_wallet_held(target_order) THEN RETURN NULL; END IF;
        IF EXISTS (
          SELECT FROM finance.order_tender_splits s
          JOIN finance.cod_custody c ON c.order_id=s.order_id AND c.store_id=ord.store_id
            AND c.currency=s.currency AND c.amount_minor=s.cash_minor AND c.status='collected'
          JOIN finance.cod_reservations r ON r.order_id=c.order_id AND r.captain_person_id=c.captain_person_id
            AND r.currency=c.currency AND r.amount_minor=c.amount_minor AND r.state='collected'
          JOIN finance.journal_entries e ON e.id=c.collect_entry_id AND e.reference_type='cod_collect'
            AND e.reference_id=c.order_id AND e.currency=c.currency AND e.amount_minor=c.amount_minor
          WHERE s.order_id=target_order AND finance.platform_cash_selected(target_order)
            AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
              WHERE p.entry_id=e.id AND p.amount_minor=s.cash_minor AND a.owner_type='platform'
                AND a.owner_id=0 AND a.account_kind='clearing' AND a.currency=s.currency)
            AND (SELECT coalesce(sum(p.amount_minor),0) FROM finance.postings p WHERE p.entry_id=e.id)=0
            AND NOT EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
              WHERE p.entry_id=e.id AND NOT (
                a.currency=s.currency AND
                ((a.owner_type='platform' AND a.owner_id=0 AND a.account_kind='clearing' AND p.amount_minor=s.cash_minor)
                 OR (a.owner_type='captain' AND a.owner_id=c.captain_person_id
                     AND a.account_kind IN ('available','earned') AND p.amount_minor<0))))
        ) THEN RETURN 'mixed'; END IF;
        RETURN NULL;
    END IF;

    SELECT EXISTS (
        SELECT FROM finance.cod_custody c
        JOIN finance.journal_entries collected ON collected.id=c.collect_entry_id
          AND collected.reference_type='cod_collect' AND collected.reference_id=target_order
          AND collected.currency=ord.currency AND collected.amount_minor=ord.total_minor
        JOIN finance.journal_entries handed ON handed.id=c.handover_entry_id
          AND handed.reference_type='cod_handover' AND handed.reference_id=target_order
          AND handed.currency=ord.currency AND handed.amount_minor=ord.total_minor
        WHERE c.order_id=target_order AND c.store_id=ord.store_id
          AND c.status='handed_over' AND c.currency=ord.currency AND c.amount_minor=ord.total_minor
    ) INTO cash_handed_over;

    SELECT EXISTS (
        SELECT FROM finance.cod_custody c
        JOIN finance.cod_reservations r ON r.order_id=c.order_id AND r.captain_person_id=c.captain_person_id
          AND r.state='collected' AND r.currency=c.currency AND r.amount_minor=c.amount_minor
        JOIN finance.journal_entries e ON e.id=c.collect_entry_id AND e.reference_type='cod_collect'
          AND e.reference_id=c.order_id AND e.currency=c.currency AND e.amount_minor=c.amount_minor
        WHERE c.order_id=target_order AND c.store_id=ord.store_id AND c.status='collected'
          AND c.currency=ord.currency AND c.amount_minor=ord.total_minor
          AND finance.platform_cash_selected(target_order)
    ) INTO platform_collected;

    SELECT EXISTS (SELECT FROM finance.journal_entries
                   WHERE idempotency_key='order_hold:' || target_order::text) INTO has_hold;
    IF cash_handed_over OR platform_collected THEN
        IF has_hold THEN RETURN NULL; END IF;
        RETURN 'cash';
    END IF;
    IF EXISTS (SELECT FROM finance.cod_custody WHERE order_id=target_order)
       OR EXISTS (SELECT FROM finance.order_tenders WHERE order_id=target_order) THEN RETURN NULL; END IF;
    IF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_hold:' || target_order::text
               AND reference_type='order_hold' AND reference_id=target_order
               AND currency=ord.currency AND amount_minor=ord.total_minor) THEN
        RETURN 'wallet';
    END IF;
    RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.order_payment_source(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.order_settlement_postings_evidence(target_order bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 WITH basis AS (
   SELECT o.id,o.currency,o.total_minor,e.id AS entry_id,e.settled_commission_bps AS bps,
     CASE WHEN t.order_id IS NOT NULL THEN t.wallet_minor
       WHEN EXISTS (SELECT FROM finance.order_tenders c WHERE c.order_id=o.id AND c.mode='cash') THEN 0
       ELSE o.total_minor END AS wallet_minor,
     CASE WHEN t.order_id IS NOT NULL THEN t.cash_minor
       WHEN EXISTS (SELECT FROM finance.order_tenders c WHERE c.order_id=o.id AND c.mode='cash') THEN o.total_minor
       ELSE 0 END AS cash_minor
   FROM commerce.orders o JOIN finance.journal_entries e ON e.idempotency_key='order_settle:'||o.id::text
     AND e.reference_type='order_settle' AND e.reference_id=o.id AND e.currency=o.currency AND e.amount_minor=o.total_minor
   JOIN finance.order_commission_terms terms ON terms.order_id=o.id AND terms.commission_bps=e.settled_commission_bps
   LEFT JOIN finance.order_tender_splits t ON t.order_id=o.id
   WHERE o.id=target_order AND (t.order_id IS NULL OR t.currency=o.currency)
     AND e.settled_commission_bps BETWEEN 0 AND 5000

 ), expected AS (
   SELECT *,trunc(total_minor::numeric*bps/10000)::bigint AS fee FROM basis
   WHERE wallet_minor::numeric+cash_minor=total_minor AND wallet_minor>=0 AND cash_minor>=0
 )
 SELECT EXISTS (
   SELECT FROM expected e WHERE
     (SELECT count(*) FROM finance.postings WHERE entry_id=e.entry_id)=
       1+CASE WHEN e.wallet_minor>0 THEN 1 ELSE 0 END
        +CASE WHEN e.fee>0 THEN 1 ELSE 0 END+CASE WHEN e.cash_minor>0 THEN 1 ELSE 0 END
     AND (e.wallet_minor=0 OR EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
       WHERE p.entry_id=e.entry_id AND p.amount_minor=-e.wallet_minor AND a.owner_type='platform'
       AND a.owner_id=0 AND a.account_kind='escrow' AND a.currency=e.currency))
     AND (e.cash_minor=0 OR EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
       WHERE p.entry_id=e.entry_id AND p.amount_minor=-e.cash_minor AND a.owner_type='platform'
       AND a.owner_id=0 AND a.account_kind='clearing' AND a.currency=e.currency))
     AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
       WHERE p.entry_id=e.entry_id AND p.amount_minor=e.total_minor-e.fee AND a.owner_type='merchant'
       AND a.account_kind='available' AND a.currency=e.currency)
     AND (e.fee=0 OR EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
       WHERE p.entry_id=e.entry_id AND p.amount_minor=e.fee AND a.owner_type='platform'
       AND a.owner_id=0 AND a.account_kind='revenue' AND a.currency=e.currency))
 );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.order_settlement_postings_evidence(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.order_tender_for_party(subject uuid, target_order bigint, target_store bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE s finance.order_tender_splits%ROWTYPE; state text;
BEGIN
  IF target_store IS NULL THEN
    IF NOT EXISTS (SELECT FROM commerce.customer_orders o WHERE o.provider_subject=subject AND o.id=target_order)
      AND NOT EXISTS (SELECT FROM identity.identity_links l JOIN operators.operators op
        ON op.person_id=l.person_id AND op.state='active' WHERE l.provider_subject=subject)
    THEN RETURN NULL; END IF;
  ELSE
    IF NOT EXISTS (SELECT FROM commerce.store_orders o WHERE o.provider_subject=subject
      AND o.id=target_order AND o.store_id=target_store) THEN RETURN NULL; END IF;
  END IF;
  SELECT * INTO s FROM finance.order_tender_splits WHERE order_id=target_order;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_release:'||target_order::text) THEN
    IF NOT finance.mixed_wallet_release_evidence(target_order) OR EXISTS (
      SELECT FROM finance.journal_entries WHERE idempotency_key='order_settle:'||target_order::text
    ) THEN RAISE EXCEPTION 'Invalid mixed release evidence' USING ERRCODE='23514'; END IF;
    state:='released';
  ELSIF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_settle:'||target_order::text) THEN
    IF NOT finance.has_verified_order_payment(target_order) THEN
      RAISE EXCEPTION 'Invalid mixed settlement evidence' USING ERRCODE='23514'; END IF;
    state:='settled';
  ELSIF EXISTS (SELECT FROM finance.cod_custody WHERE order_id=target_order) THEN
    IF finance.order_payment_source(target_order) IS DISTINCT FROM 'mixed' THEN
      RAISE EXCEPTION 'Invalid mixed cash evidence' USING ERRCODE='23514'; END IF;
    state:='cash_collected';
  ELSIF finance.mixed_wallet_held(target_order) THEN state:='wallet_held';
  ELSIF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text) THEN
    RAISE EXCEPTION 'Invalid mixed payment evidence' USING ERRCODE='23514';
  ELSE state:='unpaid'; END IF;
  RETURN jsonb_build_object('walletMinor',s.wallet_minor,'cashMinor',s.cash_minor,'currency',s.currency,'state',state);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.order_tender_for_party(subject uuid, target_order bigint, target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.order_tender_for_party(subject uuid, target_order bigint, target_store bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.read_active_order_payment(subject uuid, target_order bigint, request_key uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE o commerce.orders%ROWTYPE; h finance.journal_entries%ROWTYPE;
BEGIN
  IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN -1; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:order-payment:'||request_key::text,0));
  SELECT x.* INTO o FROM commerce.orders x JOIN identity.identity_links l
    ON l.person_id=x.customer_person_id AND l.provider_subject=subject
    WHERE x.id=target_order FOR SHARE OF x;
  IF NOT FOUND THEN RETURN 0; END IF;
  PERFORM 1 FROM identity.identity_links l WHERE l.provider_subject=subject
    AND l.person_id=o.customer_person_id FOR SHARE OF l;
  IF NOT FOUND THEN RETURN 0; END IF;
  IF EXISTS (SELECT FROM finance.order_payment_attempts WHERE request_id=request_key AND order_id<>o.id)
    OR EXISTS (SELECT FROM finance.order_payment_attempts WHERE order_id=o.id AND request_id<>request_key)
  THEN RETURN -1; END IF;
  SELECT * INTO h FROM finance.journal_entries WHERE idempotency_key='order_hold:'||o.id::text;
  IF NOT FOUND OR h.reference_type<>'order_hold' OR h.reference_id<>o.id OR h.currency<>o.currency
    OR h.amount_minor<>o.total_minor OR o.status IN ('cancelled','rejected') OR EXISTS (
      SELECT FROM finance.journal_entries WHERE idempotency_key IN ('order_release:'||o.id::text,'order_settle:'||o.id::text))
  THEN RETURN -1; END IF;
  RETURN h.id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.read_active_order_payment(subject uuid, target_order bigint, request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.read_active_order_payment(subject uuid, target_order bigint, request_key uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.read_order_payment_attempt(subject uuid, target_order bigint, request_key uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE o commerce.orders%ROWTYPE; a finance.order_payment_attempts%ROWTYPE;
  h finance.journal_entries%ROWTYPE; x finance.journal_entries%ROWTYPE; s finance.journal_entries%ROWTYPE; state text;
BEGIN
  IF subject IS NULL OR target_order IS NULL OR target_order NOT BETWEEN 1 AND 9007199254740991
    OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN '400'::jsonb; END IF;
  SELECT x0.* INTO o FROM commerce.orders x0 JOIN identity.identity_links l
    ON l.person_id=x0.customer_person_id AND l.provider_subject=subject WHERE x0.id=target_order;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO a FROM finance.order_payment_attempts WHERE order_id=o.id AND request_id=request_key
    AND customer_person_id=o.customer_person_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('orderId',o.id,'requestId',request_key,'state','absent',
    'terms',NULL,'holdEntryId',NULL,'releaseEntryId',NULL,'settlementEntryId',NULL); END IF;
  SELECT * INTO h FROM finance.journal_entries WHERE id=a.hold_entry_id;
  SELECT * INTO x FROM finance.journal_entries WHERE idempotency_key='order_release:'||o.id::text;
  SELECT * INTO s FROM finance.journal_entries WHERE idempotency_key='order_settle:'||o.id::text;
  IF s.id IS NOT NULL AND NOT finance.order_settlement_postings_evidence(o.id) THEN
    RETURN '503'::jsonb;
  END IF;
  IF NOT EXISTS (SELECT FROM finance.order_tender_splits WHERE order_id=o.id)
    AND (NOT finance.wallet_order_transfer_evidence(o.id,false)
      OR (x.id IS NOT NULL AND NOT finance.wallet_order_transfer_evidence(o.id,true)))
  THEN RETURN '503'::jsonb; END IF;
  IF EXISTS (SELECT FROM finance.order_tender_splits WHERE order_id=o.id) THEN
    IF h.id IS NULL OR h.idempotency_key<>'order_hold:'||o.id::text OR a.amount_minor<>o.total_minor OR a.currency<>o.currency OR NOT finance.mixed_wallet_hold_evidence(o.id)
      OR (x.id IS NOT NULL AND (x.reference_type<>'order_release' OR x.reference_id<>o.id OR x.currency<>o.currency
        OR NOT finance.mixed_wallet_release_evidence(o.id)))
      OR (s.id IS NOT NULL AND NOT finance.has_verified_order_payment(o.id))
      OR (x.id IS NOT NULL AND s.id IS NOT NULL) THEN RETURN '503'::jsonb; END IF;
    state:=CASE WHEN x.id IS NOT NULL THEN 'released' WHEN s.id IS NOT NULL THEN 'settled' ELSE 'held' END;
    RETURN jsonb_build_object('orderId',o.id,'requestId',a.request_id,'state',state,
      'terms',jsonb_build_object('revision',a.order_revision::text,'totalMinor',a.amount_minor,'currency',a.currency),
      'holdEntryId',h.id,'releaseEntryId',x.id,'settlementEntryId',s.id);
  END IF;
  IF h.id IS NULL OR h.idempotency_key<>'order_hold:'||o.id::text OR h.reference_type<>'order_hold'
    OR h.reference_id<>o.id OR h.currency<>a.currency OR h.amount_minor<>a.amount_minor
    OR x.id IS NOT NULL AND (x.reference_type<>'order_release' OR x.reference_id<>o.id OR x.currency<>a.currency OR x.amount_minor<>a.amount_minor)
    OR s.id IS NOT NULL AND (s.reference_type<>'order_settle' OR s.reference_id<>o.id OR s.currency<>a.currency OR s.amount_minor<>a.amount_minor)
    OR x.id IS NOT NULL AND s.id IS NOT NULL
  THEN RETURN '503'::jsonb; END IF;
  state:=CASE WHEN x.id IS NOT NULL THEN 'released' WHEN s.id IS NOT NULL THEN 'settled' ELSE 'held' END;
  RETURN jsonb_build_object('orderId',o.id,'requestId',a.request_id,'state',state,
    'terms',jsonb_build_object('revision',a.order_revision::text,'totalMinor',a.amount_minor,'currency',a.currency),
    'holdEntryId',h.id,'releaseEntryId',x.id,'settlementEntryId',s.id);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.read_order_payment_attempt(subject uuid, target_order bigint, request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.read_order_payment_attempt(subject uuid, target_order bigint, request_key uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.read_order_settlement(operator_subject uuid, target_order bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object('entryId',e.id,'referenceType',e.reference_type,
                             'referenceId',e.reference_id,'currency',e.currency,'amountMinor',e.amount_minor)
    FROM finance.journal_entries e
    WHERE e.idempotency_key='order_settle:' || target_order::text
      AND e.reference_type='order_settle' AND e.reference_id=target_order
      AND EXISTS (
        SELECT 1 FROM identity.identity_links l
        JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
        WHERE l.provider_subject=operator_subject
      );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.read_order_settlement(operator_subject uuid, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.read_order_settlement(operator_subject uuid, target_order bigint) TO scope_runtime;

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

-- +goose StatementBegin
CREATE FUNCTION finance.settle_completed_order(subject uuid, target_store bigint, target_order bigint, commission_bps integer) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    ord commerce.orders%ROWTYPE;
    owner_merchant bigint;
    is_op boolean;
    idem_key text;
    existing_id bigint;
    existing_bps integer;
    fee bigint;
    merchant_net bigint;
    escrow_acc bigint;
    merch_acc bigint;
    rev_acc bigint;
    new_entry_id bigint;
    payment_source text;
    cash_acc bigint;
    wallet_minor bigint;
    cash_minor bigint;
BEGIN
    IF commission_bps IS NULL OR commission_bps < 0 OR commission_bps > 5000 THEN
        RETURN -3;
    END IF;

    SELECT o.* INTO ord
    FROM commerce.orders o
    WHERE o.id = target_order AND o.store_id = target_store
    FOR UPDATE OF o;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT so.merchant_id INTO owner_merchant
    FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    WHERE so.store_id = target_store
    FOR SHARE OF so, m;
    IF NOT FOUND THEN RETURN 0; END IF;

    PERFORM 1 FROM identity.identity_links l
    JOIN operators.operators op ON op.person_id = l.person_id
    WHERE l.provider_subject = subject AND op.state = 'active'
    FOR SHARE OF l, op;
    is_op := FOUND;

    IF NOT is_op THEN
        PERFORM 1 FROM merchants.store_owners so
        JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
        JOIN identity.identity_links l ON l.person_id = m.person_id
        JOIN identity.store_access_grants g ON g.store_id = so.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
        WHERE so.store_id = target_store AND l.provider_subject = subject
        FOR SHARE OF so, m, l, g;
        IF NOT FOUND THEN RETURN 0; END IF;
    END IF;

    idem_key := 'order_settle:' || target_order::text;
    SELECT id, settled_commission_bps INTO existing_id, existing_bps
    FROM finance.journal_entries WHERE idempotency_key = idem_key;
    IF FOUND THEN
        -- Legacy postings do not prove the exact requested rate; never infer it.
        IF existing_bps IS DISTINCT FROM commission_bps THEN RETURN -1; END IF;
        RETURN existing_id;
    END IF;

    payment_source := finance.order_payment_source(target_order);
    IF payment_source IS NULL OR ord.status <> 'completed' OR
       NOT EXISTS (SELECT FROM finance.order_commission_terms t
                   WHERE t.order_id=target_order AND t.commission_bps=settle_completed_order.commission_bps)
    THEN RETURN -1; END IF;

    fee := trunc((ord.total_minor::numeric * commission_bps::numeric) / 10000)::bigint;
    merchant_net := ord.total_minor - fee;

    IF payment_source='mixed' THEN
        SELECT s.wallet_minor,s.cash_minor INTO wallet_minor,cash_minor
          FROM finance.order_tender_splits s WHERE s.order_id=target_order;
        escrow_acc := finance.ensure_account('platform', 0, 'escrow', ord.currency);
        cash_acc := finance.ensure_account('platform', 0, 'clearing', ord.currency);
    ELSIF payment_source='cash' THEN
        escrow_acc := finance.ensure_account('platform', 0, 'clearing', ord.currency);
    ELSE
        escrow_acc := finance.ensure_account('platform', 0, 'escrow', ord.currency);
    END IF;
    merch_acc := finance.ensure_account('merchant', owner_merchant, 'available', ord.currency);
    IF fee > 0 THEN
        rev_acc := finance.ensure_account('platform', 0, 'revenue', ord.currency);
    END IF;

    PERFORM id FROM finance.accounts WHERE id = ANY(ARRAY[escrow_acc, cash_acc, merch_acc, rev_acc]) ORDER BY id FOR UPDATE;

    new_entry_id := finance.next_entry(idem_key, 'order_settle', target_order, ord.currency, ord.total_minor);
    -- The receipt and its exact input are committed with the same postings.
    UPDATE finance.journal_entries SET settled_commission_bps = commission_bps
    WHERE id = new_entry_id;
    IF payment_source='mixed' THEN
        INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
            (new_entry_id, escrow_acc, -wallet_minor),
            (new_entry_id, cash_acc, -cash_minor),
            (new_entry_id, merch_acc, merchant_net);
    ELSE
        INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
            (new_entry_id, escrow_acc, -ord.total_minor),
            (new_entry_id, merch_acc, merchant_net);
    END IF;
    IF fee > 0 THEN
        INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
            (new_entry_id, rev_acc, fee);
        UPDATE finance.accounts SET balance_minor = balance_minor + fee WHERE id = rev_acc;
    END IF;

    IF payment_source='mixed' THEN
        UPDATE finance.accounts SET balance_minor=balance_minor-wallet_minor WHERE id=escrow_acc;
        UPDATE finance.accounts SET balance_minor=balance_minor-cash_minor WHERE id=cash_acc;
    ELSE
        UPDATE finance.accounts SET balance_minor = balance_minor - ord.total_minor WHERE id = escrow_acc;
    END IF;
    UPDATE finance.accounts SET balance_minor = balance_minor + merchant_net WHERE id = merch_acc;

    RETURN new_entry_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.settle_completed_order(subject uuid, target_store bigint, target_order bigint, commission_bps integer) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.settle_completed_order(subject uuid, target_store bigint, target_order bigint, commission_bps integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.wallet_order_transfer_evidence(target_order bigint, is_release boolean) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT EXISTS (
   SELECT FROM commerce.orders o
   JOIN finance.journal_entries e ON e.idempotency_key=
      (CASE WHEN is_release THEN 'order_release:' ELSE 'order_hold:' END)||o.id::text
     AND e.reference_type=CASE WHEN is_release THEN 'order_release' ELSE 'order_hold' END
     AND e.reference_id=o.id AND e.currency=o.currency AND e.amount_minor=o.total_minor
   WHERE o.id=target_order AND NOT EXISTS (SELECT FROM finance.order_tender_splits WHERE order_id=o.id)
     AND (SELECT count(*) FROM finance.postings WHERE entry_id=e.id)=2
     AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
       WHERE p.entry_id=e.id AND p.amount_minor=CASE WHEN is_release THEN o.total_minor ELSE -o.total_minor END
         AND a.owner_type='customer' AND a.owner_id=o.customer_person_id AND a.account_kind='available' AND a.currency=o.currency)
     AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
       WHERE p.entry_id=e.id AND p.amount_minor=CASE WHEN is_release THEN -o.total_minor ELSE o.total_minor END
         AND a.owner_type='platform' AND a.owner_id=0 AND a.account_kind='escrow' AND a.currency=o.currency)
 );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.wallet_order_transfer_evidence(target_order bigint, is_release boolean) FROM PUBLIC;
