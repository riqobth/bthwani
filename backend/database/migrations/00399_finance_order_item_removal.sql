-- +goose Up
SET LOCAL check_function_bodies = off;
ALTER TABLE finance.journal_entries DROP CONSTRAINT journal_entries_reference_type_check;
ALTER TABLE finance.journal_entries ADD CONSTRAINT journal_entries_reference_type_check CHECK
 (reference_type IN ('topup','order_hold','order_release','order_settle','cod_collect','cod_handover',
 'payout_hold','payout_release','payout_settle','captain_earn','order_refund','period_adjustment','captain_tip','order_item_release'));

CREATE TABLE finance.order_item_adjustments (
 proposal_id uuid PRIMARY KEY REFERENCES commerce.order_item_removal_proposals(id),
 order_id bigint NOT NULL REFERENCES commerce.orders(id),
 quote jsonb NOT NULL,
 release_entry_id bigint UNIQUE REFERENCES finance.journal_entries(id),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

-- +goose StatementBegin
CREATE FUNCTION finance.effective_order_tender(target_order bigint) RETURNS TABLE(mode text,wallet_minor bigint,cash_minor bigint)
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce(a.quote->>'tenderMode',t.mode,'wallet'),
   coalesce((a.quote->>'newWalletMinor')::bigint,s.wallet_minor,
     CASE WHEN t.mode='cash' THEN 0 ELSE o.total_minor END),
   coalesce((a.quote->>'newCashMinor')::bigint,s.cash_minor,
     CASE WHEN t.mode='cash' THEN o.total_minor ELSE 0 END)
 FROM commerce.orders o LEFT JOIN finance.order_tenders t ON t.order_id=o.id
 LEFT JOIN finance.order_tender_splits s ON s.order_id=o.id
 LEFT JOIN LATERAL (
   SELECT p.quote FROM commerce.order_item_removal_proposals p
   JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted
   WHERE p.order_id=o.id ORDER BY d.result_revision DESC LIMIT 1
 ) a ON true WHERE o.id=target_order;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.effective_order_tender(target_order bigint) FROM PUBLIC;

-- A hold is proved at its original payment revision. Later releases are separate entries.
-- +goose StatementBegin
CREATE FUNCTION finance.order_item_hold_evidence(target_order bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT EXISTS (
  SELECT FROM commerce.orders o
  JOIN finance.order_payment_attempts a ON a.order_id=o.id AND a.customer_person_id=o.customer_person_id
    AND a.currency=o.currency AND a.order_revision<=o.revision
  JOIN finance.journal_entries h ON h.id=a.hold_entry_id AND h.idempotency_key='order_hold:'||o.id::text
    AND h.reference_type='order_hold' AND h.reference_id=o.id AND h.currency=o.currency
  LEFT JOIN finance.order_tender_splits s ON s.order_id=o.id
  LEFT JOIN LATERAL (
   SELECT p.quote FROM commerce.order_item_removal_proposals p
   JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted
   WHERE p.order_id=o.id AND d.result_revision<=a.order_revision ORDER BY d.result_revision DESC LIMIT 1
  ) prior ON true
  WHERE o.id=target_order
    AND a.amount_minor=coalesce((prior.quote->>'newTotalMinor')::bigint,o.total_minor)
    AND h.amount_minor=coalesce((prior.quote->>'newWalletMinor')::bigint,s.wallet_minor,a.amount_minor)
    AND (SELECT count(*) FROM finance.postings WHERE entry_id=h.id)=2
    AND EXISTS(SELECT FROM finance.postings p JOIN finance.accounts ac ON ac.id=p.account_id
      WHERE p.entry_id=h.id AND p.amount_minor=-h.amount_minor AND ac.owner_type='customer'
       AND ac.owner_id=o.customer_person_id AND ac.account_kind='available' AND ac.currency=o.currency)
    AND EXISTS(SELECT FROM finance.postings p JOIN finance.accounts ac ON ac.id=p.account_id
      WHERE p.entry_id=h.id AND p.amount_minor=h.amount_minor AND ac.owner_type='platform'
       AND ac.owner_id=0 AND ac.account_kind='escrow' AND ac.currency=o.currency)
 );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.order_item_hold_evidence(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.order_item_adjustment_evidence(target_order bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT NOT EXISTS (
  SELECT FROM commerce.order_item_removal_proposals p
  JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted
  LEFT JOIN finance.order_item_adjustments a ON a.proposal_id=p.id AND a.order_id=p.order_id
  LEFT JOIN finance.journal_entries j ON j.id=a.release_entry_id
  JOIN commerce.orders o ON o.id=p.order_id
  WHERE p.order_id=target_order AND (
   a.proposal_id IS NULL OR a.quote IS DISTINCT FROM p.quote OR
   CASE WHEN (p.quote->>'walletReleaseMinor')::bigint>0 THEN
    j.id IS NULL OR j.idempotency_key<>'order_item_release:'||p.id::text
    OR j.reference_type<>'order_item_release' OR j.reference_id<>o.id OR j.currency<>o.currency
    OR j.amount_minor<>(p.quote->>'walletReleaseMinor')::bigint
    OR (SELECT count(*) FROM finance.postings WHERE entry_id=j.id)<>2
    OR NOT EXISTS(SELECT FROM finance.postings x JOIN finance.accounts ac ON ac.id=x.account_id
      WHERE x.entry_id=j.id AND x.amount_minor=j.amount_minor AND ac.owner_type='customer'
       AND ac.owner_id=o.customer_person_id AND ac.account_kind='available' AND ac.currency=o.currency)
    OR NOT EXISTS(SELECT FROM finance.postings x JOIN finance.accounts ac ON ac.id=x.account_id
      WHERE x.entry_id=j.id AND x.amount_minor=-j.amount_minor AND ac.owner_type='platform'
       AND ac.owner_id=0 AND ac.account_kind='escrow' AND ac.currency=o.currency)
   ELSE a.release_entry_id IS NOT NULL END
  )
 );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.order_item_adjustment_evidence(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.order_item_held_minor(target_order bigint) RETURNS bigint
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE h bigint; w bigint; released numeric;
BEGIN
 IF NOT finance.order_item_hold_evidence(target_order)
    OR NOT finance.order_item_adjustment_evidence(target_order) THEN RETURN NULL; END IF;
 SELECT amount_minor INTO h FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text;
 SELECT wallet_minor INTO w FROM finance.effective_order_tender(target_order);
 SELECT coalesce(sum((p.quote->>'walletReleaseMinor')::numeric),0) INTO released
 FROM commerce.order_item_removal_proposals p
 JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted
 WHERE p.order_id=target_order;
 IF h::numeric-released<>w OR w<=0 THEN RETURN NULL; END IF;
 RETURN w;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.order_item_held_minor(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.quote_order_item_removal(target_order bigint,item_ids bigint[]) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE o commerce.orders%ROWTYPE; e record; t record; p jsonb; r finance.cod_reservations%ROWTYPE;
 s numeric; exact_lines boolean; all_n bigint; matched bigint; total numeric; w numeric; c numeric; delta bigint;
 held boolean; h bigint; reservation jsonb; original_wallet bigint; original_cash bigint;
BEGIN
 SELECT * INTO o FROM commerce.orders WHERE id=target_order;
 IF NOT FOUND OR o.status NOT IN ('accepted','ready') OR item_ids IS NULL OR cardinality(item_ids)=0
    OR item_ids IS DISTINCT FROM ARRAY(SELECT DISTINCT x FROM unnest(item_ids) x ORDER BY x)
    OR EXISTS(SELECT FROM commerce.order_measured_quantities WHERE order_id=target_order)
 THEN RETURN NULL; END IF;
 SELECT * INTO e FROM commerce.effective_order_economics WHERE order_id=target_order;
 SELECT * INTO t FROM finance.effective_order_tender(target_order);
 IF e.total_minor IS NULL OR e.total_minor<=0 OR e.subtotal_minor::numeric-e.discount_minor<>e.total_minor
   OR t.wallet_minor IS NULL OR t.cash_minor IS NULL OR t.wallet_minor::numeric+t.cash_minor<>e.total_minor
   OR t.wallet_minor<0 OR t.cash_minor<0 OR t.mode NOT IN ('wallet','cash','mixed')
   OR NOT finance.order_item_adjustment_evidence(target_order)
   OR NOT promotions.order_item_adjustment_evidence(target_order)
   OR finance.order_cancellation_effect(target_order) NOT IN ('held','unpaid')
   OR EXISTS(SELECT FROM finance.cod_custody WHERE order_id=target_order)
   OR EXISTS(SELECT FROM finance.journal_entries WHERE reference_id=target_order
      AND reference_type IN ('order_release','order_settle','cod_collect','cod_handover'))
 THEN RETURN NULL; END IF;
 SELECT count(*),count(*) FILTER(WHERE item_id=ANY(item_ids)),
   coalesce(sum(line_total_minor::numeric) FILTER(WHERE NOT(item_id=ANY(item_ids))),0),
   bool_and(unit_price_minor::numeric*quantity=line_total_minor)
 INTO all_n,matched,s,exact_lines FROM commerce.effective_order_items WHERE order_id=target_order;
 -- Check the same canonical whole-line facts used at checkout.
 IF matched<>cardinality(item_ids) OR matched>=all_n OR NOT exact_lines OR s>9007199254740991
    OR (SELECT coalesce(sum(line_total_minor::numeric),0) FROM commerce.effective_order_items WHERE order_id=target_order)<>e.subtotal_minor
 THEN RETURN NULL; END IF;
 p:=promotions.order_item_removal_economics(target_order,s::bigint);
 IF p IS NULL THEN RETURN NULL; END IF;
 total:=s-(p->>'discountMinor')::numeric;
 IF total<=0 OR total>e.total_minor OR total>9007199254740991 THEN RETURN NULL; END IF;
 IF t.mode='mixed' THEN
  SELECT wallet_minor,cash_minor INTO original_wallet,original_cash FROM finance.order_tender_splits WHERE order_id=target_order;
  IF original_wallet IS NULL OR original_cash IS NULL OR original_wallet::numeric+original_cash<>o.total_minor
    OR mod(total*original_wallet,o.total_minor)<>0 THEN RETURN NULL; END IF;
  w:=total*original_wallet/o.total_minor; c:=total-w;
 ELSIF t.mode='wallet' THEN w:=total; c:=0;
 ELSE w:=0; c:=total; END IF;
 IF w>t.wallet_minor OR c>t.cash_minor THEN RETURN NULL; END IF;
 held:=EXISTS(SELECT FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text
       OR (reference_id=target_order AND reference_type='order_hold'));
 IF held THEN
  IF t.mode='cash' OR finance.order_item_held_minor(target_order) IS DISTINCT FROM t.wallet_minor THEN RETURN NULL; END IF;
  SELECT id INTO h FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text;
 ELSE
  IF EXISTS(SELECT FROM finance.order_payment_attempts WHERE order_id=target_order) THEN RETURN NULL; END IF;
 END IF;
 SELECT * INTO r FROM finance.cod_reservations WHERE order_id=target_order AND state='reserved';
 IF FOUND THEN
  IF r.amount_minor<>t.cash_minor OR r.currency<>o.currency OR NOT EXISTS(
    SELECT FROM finance.cod_source_allocations a WHERE a.order_id=target_order
      AND a.assignment_revision=r.assignment_revision AND a.funded_minor::numeric+a.earned_minor=r.amount_minor)
  THEN RETURN NULL; END IF;
  reservation:=to_jsonb(r);
 END IF;
 delta:=CASE WHEN held THEN t.wallet_minor-w::bigint ELSE 0 END;
 RETURN jsonb_build_object('newTotalMinor',total::bigint,'currentTotalMinor',e.total_minor,
  'subtotalMinor',s::bigint,'discountMinor',(p->>'discountMinor')::bigint,'currency',o.currency,
  'currentWalletMinor',t.wallet_minor,'newWalletMinor',w::bigint,'currentCashMinor',t.cash_minor,
  'newCashMinor',c::bigint,'walletReleaseMinor',delta,'tenderMode',t.mode,'holdEntryId',h,
  'itemIds',to_jsonb(item_ids),'currentRevision',o.revision,'promotion',p,'codReservation',reservation);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.quote_order_item_removal(target_order bigint,item_ids bigint[]) FROM PUBLIC;

-- Reserve an explicit cash amount before the decision is visible in the effective view.
-- The same account locks and allocation priority are used by ordinary assignment.
-- +goose StatementBegin
CREATE FUNCTION finance.reserve_order_adjusted_cod(target_order bigint,captain bigint,revision bigint,cash_due bigint) RETURNS boolean
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE o commerce.orders%ROWTYPE; funded bigint; earned bigint; fbal bigint; ebal bigint;
 favail numeric; eavail numeric; fpart bigint; epart bigint;
BEGIN
 SELECT * INTO STRICT o FROM commerce.orders WHERE id=target_order;
 IF cash_due IS NULL OR cash_due<=0 THEN RETURN false; END IF;
 funded:=finance.ensure_account('captain',captain,'available',o.currency);
 earned:=finance.ensure_account('captain',captain,'earned',o.currency);
 PERFORM id FROM finance.accounts WHERE id IN (funded,earned) ORDER BY id FOR UPDATE;
 SELECT balance_minor INTO fbal FROM finance.accounts WHERE id=funded;
 SELECT balance_minor INTO ebal FROM finance.accounts WHERE id=earned;
 favail:=fbal-finance.cod_reserved_minor(funded); eavail:=ebal-finance.cod_reserved_minor(earned);
 IF favail<0 OR eavail<0 OR favail+eavail<cash_due THEN RETURN false; END IF;
 fpart:=least(favail,cash_due)::bigint; epart:=cash_due-fpart;
 INSERT INTO finance.cod_reservations VALUES(target_order,revision,captain,funded,o.currency,cash_due,'reserved');
 INSERT INTO finance.cod_source_allocations VALUES(target_order,revision,fpart,epart);
 RETURN true;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.reserve_order_adjusted_cod(target_order bigint,captain bigint,revision bigint,cash_due bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.apply_order_item_adjustment(target_order bigint,proposal uuid,quote jsonb) RETURNS void
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE o commerce.orders%ROWTYPE; r finance.cod_reservations%ROWTYPE; actual jsonb; amount bigint;
 escrow bigint; customer bigint; funded bigint; earned bigint; entry bigint; has_reservation boolean;
BEGIN
 SELECT * INTO STRICT o FROM commerce.orders WHERE id=target_order FOR UPDATE;
 SELECT finance.quote_order_item_removal(target_order,p.item_ids) INTO actual
 FROM commerce.order_item_removal_proposals p WHERE p.id=proposal AND p.order_id=target_order
   AND p.expected_revision=o.revision AND p.quote=apply_order_item_adjustment.quote;
 IF actual IS NULL OR actual IS DISTINCT FROM quote THEN
  RAISE EXCEPTION 'Finance adjustment quote changed' USING ERRCODE='23514';
 END IF;
 SELECT * INTO r FROM finance.cod_reservations WHERE order_id=target_order AND state='reserved' FOR UPDATE;
 has_reservation:=FOUND;
 amount:=(quote->>'walletReleaseMinor')::bigint;
 IF has_reservation THEN
  funded:=finance.ensure_account('captain',r.captain_person_id,'available',o.currency);
  earned:=finance.ensure_account('captain',r.captain_person_id,'earned',o.currency);
 END IF;
 IF amount>0 THEN
  escrow:=finance.ensure_account('platform',0,'escrow',o.currency);
  customer:=finance.ensure_account('customer',o.customer_person_id,'available',o.currency);
 END IF;
 -- Lock every account once in the same global order as payment and collection.
 PERFORM id FROM finance.accounts WHERE id=ANY(ARRAY[funded,earned,escrow,customer]) ORDER BY id FOR UPDATE;
 IF has_reservation THEN
  PERFORM finance.release_platform_cod(target_order);
  IF NOT finance.reserve_order_adjusted_cod(target_order,r.captain_person_id,o.revision+1,(quote->>'newCashMinor')::bigint) THEN
   RAISE EXCEPTION 'Adjusted COD reservation unavailable' USING ERRCODE='23514';
  END IF;
 END IF;
 IF amount>0 THEN
  IF (SELECT balance_minor FROM finance.accounts WHERE id=escrow)<amount OR
    (SELECT balance_minor::numeric+amount FROM finance.accounts WHERE id=customer)>9007199254740991 THEN
   RAISE EXCEPTION 'Adjusted wallet balance unavailable' USING ERRCODE='23514';
  END IF;
  entry:=finance.next_entry('order_item_release:'||proposal::text,'order_item_release',target_order,o.currency,amount);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,escrow,-amount),(entry,customer,amount);
  UPDATE finance.accounts SET balance_minor=balance_minor-amount WHERE id=escrow;
  UPDATE finance.accounts SET balance_minor=balance_minor+amount WHERE id=customer;
 END IF;
 INSERT INTO finance.order_item_adjustments(proposal_id,order_id,quote,release_entry_id)
 VALUES(proposal,target_order,quote,entry);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.apply_order_item_adjustment(target_order bigint,proposal uuid,quote jsonb) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.hold_order_payment(subject uuid, target_order bigint, request_key uuid) RETURNS bigint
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
    IF (SELECT total_minor FROM commerce.effective_order_economics WHERE order_id=target_order) = 0 OR NOT EXISTS (SELECT FROM finance.order_commission_terms WHERE order_id = target_order) OR
       ord.status NOT IN ('pending', 'accepted', 'ready') THEN
        RETURN -1;
    END IF;

    cust_acc := finance.ensure_account('customer', ord.customer_person_id, 'available', ord.currency);
    escrow_acc := finance.ensure_account('platform', 0, 'escrow', ord.currency);

    PERFORM id FROM finance.accounts WHERE id IN (cust_acc, escrow_acc) ORDER BY id FOR UPDATE;

    SELECT balance_minor INTO cust_bal FROM finance.accounts WHERE id = cust_acc;
    IF cust_bal < (SELECT total_minor FROM commerce.effective_order_economics WHERE order_id=target_order) THEN
        RETURN -3;
    END IF;

    new_entry_id := finance.next_entry(idem_key, 'order_hold', target_order, ord.currency, (SELECT total_minor FROM commerce.effective_order_economics WHERE order_id=target_order));
    INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
        (new_entry_id, cust_acc, -(SELECT total_minor FROM commerce.effective_order_economics WHERE order_id=target_order)),
        (new_entry_id, escrow_acc, (SELECT total_minor FROM commerce.effective_order_economics WHERE order_id=target_order));

    UPDATE finance.accounts SET balance_minor = balance_minor - (SELECT total_minor FROM commerce.effective_order_economics WHERE order_id=target_order) WHERE id = cust_acc;
    UPDATE finance.accounts SET balance_minor = balance_minor + (SELECT total_minor FROM commerce.effective_order_economics WHERE order_id=target_order) WHERE id = escrow_acc;

    RETURN new_entry_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.hold_order_payment(subject uuid, target_order bigint, request_key uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.hold_mixed_order_payment(subject uuid, target_order bigint, request_key uuid, expected_revision bigint, expected_amount bigint, expected_currency text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE ord commerce.orders%ROWTYPE; split finance.order_tender_splits%ROWTYPE;
  attempt finance.order_payment_attempts%ROWTYPE; person bigint; customer_acc bigint; escrow_acc bigint;
  balance bigint; entry bigint; tender record;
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
  SELECT * INTO tender FROM finance.effective_order_tender(target_order);
  SELECT * INTO split FROM finance.order_tender_splits WHERE order_id=target_order;
  IF NOT FOUND OR split.currency<>ord.currency OR split.wallet_minor::numeric+split.cash_minor<>ord.total_minor
    OR ord.currency<>expected_currency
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
  IF tender.wallet_minor::numeric+tender.cash_minor<>expected_amount OR ord.revision<>expected_revision OR ord.status NOT IN ('pending','accepted','ready')
    OR EXISTS (SELECT FROM finance.order_payment_attempts WHERE order_id=target_order)
    OR EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key IN
      ('order_hold:'||target_order::text,'order_release:'||target_order::text,'order_settle:'||target_order::text))
  THEN RETURN -1; END IF;
  customer_acc:=finance.ensure_account('customer',person,'available',ord.currency);
  escrow_acc:=finance.ensure_account('platform',0,'escrow',ord.currency);
  PERFORM id FROM finance.accounts WHERE id IN (customer_acc,escrow_acc) ORDER BY id FOR UPDATE;
  SELECT balance_minor INTO balance FROM finance.accounts WHERE id=customer_acc;
  IF balance<tender.wallet_minor THEN RETURN -3; END IF;
  entry:=finance.next_entry('order_hold:'||target_order::text,'order_hold',target_order,ord.currency,tender.wallet_minor);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES
    (entry,customer_acc,-tender.wallet_minor),(entry,escrow_acc,tender.wallet_minor);
  UPDATE finance.accounts SET balance_minor=balance_minor-tender.wallet_minor WHERE id=customer_acc;
  UPDATE finance.accounts SET balance_minor=balance_minor+tender.wallet_minor WHERE id=escrow_acc;
  INSERT INTO finance.order_payment_attempts(request_id,order_id,customer_person_id,order_revision,amount_minor,currency,hold_entry_id)
    VALUES(request_key,target_order,person,expected_revision,expected_amount,expected_currency,entry);
  RETURN entry;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.hold_mixed_order_payment(subject uuid, target_order bigint, request_key uuid, expected_revision bigint, expected_amount bigint, expected_currency text) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.hold_order_payment_fenced(subject uuid, target_order bigint, request_key uuid, expected_revision bigint, expected_amount bigint, expected_currency text) RETURNS bigint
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
      OR a.amount_minor<>expected_amount OR a.currency<>expected_currency
      OR o.currency<>a.currency OR o.status IN ('cancelled','rejected') THEN RETURN -1; END IF;
    SELECT * INTO h FROM finance.journal_entries WHERE id=a.hold_entry_id;
    IF NOT FOUND OR h.idempotency_key<>'order_hold:'||o.id::text OR h.reference_type<>'order_hold'
      OR h.reference_id<>o.id OR h.currency<>a.currency OR h.amount_minor<>a.amount_minor OR EXISTS (
        SELECT FROM finance.journal_entries WHERE idempotency_key IN ('order_release:'||o.id::text,'order_settle:'||o.id::text))
    THEN RETURN -1; END IF;
    RETURN h.id;
  END IF;
  IF o.revision<>expected_revision OR (SELECT total_minor FROM commerce.effective_order_economics WHERE order_id=target_order)<>expected_amount OR o.currency<>expected_currency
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

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.mixed_wallet_hold_evidence(target_order bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT CASE WHEN EXISTS(SELECT FROM commerce.order_item_removal_proposals p
   JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted WHERE p.order_id=target_order)
 THEN EXISTS(SELECT FROM finance.order_tender_splits WHERE order_id=target_order)
   AND finance.order_item_hold_evidence(target_order) AND finance.order_item_adjustment_evidence(target_order)
 ELSE (SELECT EXISTS (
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
  )) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.mixed_wallet_hold_evidence(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.mixed_wallet_release_evidence(target_order bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT EXISTS(SELECT FROM finance.order_tender_splits WHERE order_id=target_order)
  AND EXISTS(
   SELECT FROM commerce.orders o JOIN finance.journal_entries e
    ON e.idempotency_key='order_release:'||o.id::text AND e.reference_type='order_release'
     AND e.reference_id=o.id AND e.currency=o.currency AND e.amount_minor=finance.order_item_held_minor(o.id)
   WHERE o.id=target_order AND (SELECT count(*) FROM finance.postings WHERE entry_id=e.id)=2
    AND EXISTS(SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
     WHERE p.entry_id=e.id AND p.amount_minor=e.amount_minor AND a.owner_type='customer'
      AND a.owner_id=o.customer_person_id AND a.account_kind='available' AND a.currency=o.currency)
    AND EXISTS(SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
     WHERE p.entry_id=e.id AND p.amount_minor=-e.amount_minor AND a.owner_type='platform'
      AND a.owner_id=0 AND a.account_kind='escrow' AND a.currency=o.currency)
  );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.mixed_wallet_release_evidence(target_order bigint) FROM PUBLIC;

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

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.wallet_order_transfer_evidence(target_order bigint, is_release boolean) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT CASE WHEN EXISTS (
  SELECT FROM commerce.order_item_removal_proposals p JOIN commerce.order_item_removal_decisions d
    ON d.proposal_id=p.id AND d.accepted WHERE p.order_id=target_order
 ) THEN CASE WHEN NOT is_release THEN finance.order_item_hold_evidence(target_order)
   AND finance.order_item_adjustment_evidence(target_order)
 ELSE EXISTS (
  SELECT FROM commerce.orders o JOIN finance.journal_entries e
   ON e.idempotency_key='order_release:'||o.id::text AND e.reference_type='order_release'
    AND e.reference_id=o.id AND e.currency=o.currency AND e.amount_minor=finance.order_item_held_minor(o.id)
  WHERE o.id=target_order AND (SELECT count(*) FROM finance.postings WHERE entry_id=e.id)=2
   AND EXISTS(SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
    WHERE p.entry_id=e.id AND p.amount_minor=e.amount_minor AND a.owner_type='customer'
     AND a.owner_id=o.customer_person_id AND a.account_kind='available' AND a.currency=o.currency)
   AND EXISTS(SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
    WHERE p.entry_id=e.id AND p.amount_minor=-e.amount_minor AND a.owner_type='platform'
     AND a.owner_id=0 AND a.account_kind='escrow' AND a.currency=o.currency)
 ) END ELSE (SELECT EXISTS (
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
 )) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.wallet_order_transfer_evidence(target_order bigint, is_release boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.cancellation_hold_evidence(target_order bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT finance.order_item_hold_evidence(target_order) AND finance.order_item_adjustment_evidence(target_order)
 AND NOT EXISTS(SELECT FROM finance.order_tenders WHERE order_id=target_order AND mode='cash')
 AND NOT EXISTS(SELECT FROM finance.journal_entries WHERE reference_id=target_order AND reference_type='order_hold'
   AND id IS DISTINCT FROM (SELECT hold_entry_id FROM finance.order_payment_attempts WHERE order_id=target_order));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.cancellation_hold_evidence(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.settle_completed_order(subject uuid, target_store bigint, target_order bigint, commission_bps integer) RETURNS bigint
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
    effective_total bigint;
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

    SELECT total_minor INTO effective_total FROM commerce.effective_order_economics WHERE order_id=target_order;
    fee := trunc((effective_total::numeric * commission_bps::numeric) / 10000)::bigint;
    merchant_net := effective_total - fee;

    IF payment_source='mixed' THEN
        SELECT s.wallet_minor,s.cash_minor INTO wallet_minor,cash_minor
          FROM finance.effective_order_tender(target_order) s;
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

    new_entry_id := finance.next_entry(idem_key, 'order_settle', target_order, ord.currency, effective_total);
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
            (new_entry_id, escrow_acc, -effective_total),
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
        UPDATE finance.accounts SET balance_minor = balance_minor - effective_total WHERE id = escrow_acc;
    END IF;
    UPDATE finance.accounts SET balance_minor = balance_minor + merchant_net WHERE id = merch_acc;

    RETURN new_entry_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.settle_completed_order(subject uuid, target_store bigint, target_order bigint, commission_bps integer) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.order_settlement_postings_evidence(target_order bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 WITH basis AS (
   SELECT o.id,o.currency,eco.total_minor,e.id AS entry_id,e.settled_commission_bps AS bps,
     t.wallet_minor AS wallet_minor,
     t.cash_minor AS cash_minor
   FROM commerce.orders o JOIN commerce.effective_order_economics eco ON eco.order_id=o.id JOIN finance.journal_entries e ON e.idempotency_key='order_settle:'||o.id::text
     AND e.reference_type='order_settle' AND e.reference_id=o.id AND e.currency=o.currency AND e.amount_minor=eco.total_minor
   JOIN finance.order_commission_terms terms ON terms.order_id=o.id AND terms.commission_bps=e.settled_commission_bps
   LEFT JOIN LATERAL finance.effective_order_tender(o.id) t ON true
   WHERE o.id=target_order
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
CREATE OR REPLACE FUNCTION finance.collect_platform_cod(captain bigint, target_order bigint, request_key uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE ord commerce.orders%ROWTYPE; res finance.cod_reservations%ROWTYPE;
  rec finance.cod_custody%ROWTYPE; clearing bigint; earned bigint; expense bigint; entry bigint;
  fpart bigint; epart bigint; fbal bigint; ebal bigint; cbal bigint; cash_due bigint;
BEGIN
  IF NOT finance.platform_cash_selected(target_order) THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO STRICT ord FROM commerce.orders WHERE id=target_order;
  SELECT cash_minor INTO cash_due FROM finance.effective_order_tender(target_order);
  SELECT * INTO res FROM finance.cod_reservations WHERE order_id=target_order
    AND captain_person_id=captain AND state='reserved' FOR UPDATE;
  IF NOT FOUND OR res.currency<>ord.currency OR res.amount_minor<>cash_due THEN RETURN '409'::jsonb; END IF;
  IF NOT EXISTS (SELECT FROM fulfillment.deliveries WHERE order_id=target_order AND captain_id=captain AND stage='delivered')
     OR (EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text)
         AND NOT EXISTS (SELECT FROM finance.order_tender_splits WHERE order_id=target_order))
     OR EXISTS (SELECT FROM finance.cod_custody WHERE order_id=target_order) THEN RETURN '409'::jsonb; END IF;
  SELECT funded_minor,earned_minor INTO fpart,epart FROM finance.cod_source_allocations
    WHERE order_id=target_order AND assignment_revision=res.assignment_revision;
  IF NOT FOUND THEN fpart:=res.amount_minor; epart:=0; END IF;
  IF fpart::numeric+epart<>res.amount_minor THEN RAISE EXCEPTION 'Invalid COD allocation' USING ERRCODE='23514'; END IF;
  earned:=finance.ensure_account('captain',captain,'earned',ord.currency);
  clearing:=finance.ensure_account('platform',0,'clearing',ord.currency);
  -- The custody trigger may accrue pay. Lock its expense account in the
  -- same ordered set to avoid a cycle with a concurrent wallet completion.
  IF EXISTS (SELECT FROM finance.synthetic_captain_pay_assignments a
             WHERE a.order_id=target_order AND a.captain_id=captain) THEN
    expense:=finance.ensure_account('platform',0,'expense',ord.currency);
  END IF;
  PERFORM id FROM finance.accounts WHERE id IN (res.account_id,earned,clearing,expense) ORDER BY id FOR UPDATE;
  SELECT balance_minor INTO fbal FROM finance.accounts WHERE id=res.account_id;
  SELECT balance_minor INTO ebal FROM finance.accounts WHERE id=earned;
  SELECT balance_minor INTO cbal FROM finance.accounts WHERE id=clearing;
  IF fbal<finance.cod_reserved_minor(res.account_id) OR ebal<finance.cod_reserved_minor(earned)
     OR cbal::numeric+cash_due>9007199254740991 THEN RETURN '409'::jsonb; END IF;
  entry:=finance.next_entry('cod_collect:'||request_key::text,'cod_collect',target_order,ord.currency,cash_due);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,clearing,cash_due);
  IF fpart>0 THEN
    INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,res.account_id,-fpart);
    UPDATE finance.accounts SET balance_minor=balance_minor-fpart WHERE id=res.account_id;
  END IF;
  IF epart>0 THEN
    INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,earned,-epart);
    UPDATE finance.accounts SET balance_minor=balance_minor-epart WHERE id=earned;
  END IF;
  UPDATE finance.accounts SET balance_minor=balance_minor+cash_due WHERE id=clearing;
  UPDATE finance.cod_reservations SET state='collected' WHERE order_id=target_order AND assignment_revision=res.assignment_revision;
  INSERT INTO finance.cod_custody(order_id,captain_person_id,store_id,currency,amount_minor,status,collect_request_id,collect_entry_id)
  VALUES(target_order,captain,ord.store_id,ord.currency,cash_due,'collected',request_key,entry) RETURNING * INTO rec;
  RETURN finance.cod_custody_json(rec);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.collect_platform_cod(captain bigint, target_order bigint, request_key uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.reserve_platform_cod(target_order bigint, captain bigint, revision bigint) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE ord commerce.orders%ROWTYPE; funded bigint; earned bigint; fbal bigint; ebal bigint;
  favail numeric; eavail numeric; fpart bigint; epart bigint; cash_due bigint;
BEGIN
  IF NOT finance.platform_cash_selected(target_order) THEN RETURN false; END IF;
  SELECT * INTO STRICT ord FROM commerce.orders WHERE id=target_order;
  SELECT cash_minor INTO cash_due FROM finance.effective_order_tender(target_order);
  funded:=finance.ensure_account('captain',captain,'available',ord.currency);
  earned:=finance.ensure_account('captain',captain,'earned',ord.currency);
  PERFORM id FROM finance.accounts WHERE id IN (funded,earned) ORDER BY id FOR UPDATE;
  SELECT balance_minor INTO fbal FROM finance.accounts WHERE id=funded;
  SELECT balance_minor INTO ebal FROM finance.accounts WHERE id=earned;
  favail:=fbal-finance.cod_reserved_minor(funded);
  eavail:=ebal-finance.cod_reserved_minor(earned);
  IF favail<0 OR eavail<0 OR favail+eavail<cash_due THEN RETURN false; END IF;
  fpart:=least(favail,cash_due)::bigint;
  epart:=cash_due-fpart;
  INSERT INTO finance.cod_reservations VALUES(target_order,revision,captain,funded,ord.currency,cash_due,'reserved');
  INSERT INTO finance.cod_source_allocations VALUES(target_order,revision,fpart,epart);
  RETURN true;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.reserve_platform_cod(target_order bigint, captain bigint, revision bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.record_cod_collection(subject uuid, target_order bigint, request_key uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    existing_rec finance.cod_custody%ROWTYPE;
    ord commerce.orders%ROWTYPE;
    del fulfillment.deliveries%ROWTYPE;
    clearing_acc bigint;
    escrow_acc bigint;
    new_entry_id bigint;
    cash_due bigint;
    rec finance.cod_custody%ROWTYPE;
BEGIN
    IF subject IS NULL OR target_order IS NULL OR target_order < 1 OR request_key IS NULL THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT c.person_id INTO actor
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id
    WHERE l.provider_subject = subject AND c.active = true
    FOR SHARE OF l, c;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;

    SELECT * INTO existing_rec
    FROM finance.cod_custody
    WHERE collect_request_id = request_key;
    IF FOUND THEN
        IF existing_rec.order_id = target_order AND existing_rec.captain_person_id = actor THEN
            RETURN finance.cod_custody_json(existing_rec);
        END IF;
        RETURN '409'::jsonb;
    END IF;

    SELECT * INTO ord
    FROM commerce.orders
    WHERE id = target_order
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;

    -- Another attempt may have committed while this transaction waited for
    -- the order lock. Return its original receipt for the same request.
    SELECT * INTO existing_rec FROM finance.cod_custody WHERE collect_request_id=request_key;
    IF FOUND THEN
        IF existing_rec.order_id=target_order AND existing_rec.captain_person_id=actor THEN
            RETURN finance.cod_custody_json(existing_rec);
        END IF;
        RETURN '409'::jsonb;
    END IF;

    SELECT * INTO del
    FROM fulfillment.deliveries
    WHERE order_id = target_order
    FOR UPDATE;
    IF NOT FOUND OR del.captain_id IS DISTINCT FROM actor THEN
        RETURN '404'::jsonb;
    END IF;

    -- Platform Captains retain cash against their reserved balance.
    -- Historical receipts are reconciled above without creating new postings.
    IF ord.delivery_source = 'bthwani' THEN
        RETURN finance.collect_platform_cod(actor, ord.id, request_key);
    END IF;
    IF del.stage <> 'delivered' THEN
        RETURN '409'::jsonb;
    END IF;

    IF EXISTS (SELECT 1 FROM finance.cod_custody WHERE order_id = target_order) THEN
        RETURN '409'::jsonb;
    END IF;

    -- Do not allow COD cash collection on wallet-paid orders that already hold escrow.
    IF EXISTS (
        SELECT 1 FROM finance.journal_entries
        WHERE reference_type = 'order_hold' AND reference_id = target_order
    ) THEN
        RETURN '409'::jsonb;
    END IF;

    SELECT cash_minor INTO cash_due FROM finance.effective_order_tender(target_order);
    IF cash_due IS NULL OR cash_due<=0 THEN RETURN '409'::jsonb; END IF;
    clearing_acc := finance.ensure_account('platform', 0, 'clearing', ord.currency);
    escrow_acc := finance.ensure_account('captain', actor, 'escrow', ord.currency);

    PERFORM id FROM finance.accounts WHERE id IN (clearing_acc, escrow_acc) ORDER BY id FOR UPDATE;

    new_entry_id := finance.next_entry(
        'cod_collect:' || request_key::text,
        'cod_collect',
        target_order,
        ord.currency,
        cash_due
    );
    INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
        (new_entry_id, clearing_acc, -cash_due),
        (new_entry_id, escrow_acc, cash_due);

    UPDATE finance.accounts SET balance_minor = balance_minor - cash_due WHERE id = clearing_acc;
    UPDATE finance.accounts SET balance_minor = balance_minor + cash_due WHERE id = escrow_acc;

    INSERT INTO finance.cod_custody (
        order_id, captain_person_id, store_id, currency, amount_minor,
        status, collect_request_id, collect_entry_id
    ) VALUES (
        target_order, actor, ord.store_id, ord.currency, cash_due,
        'collected', request_key, new_entry_id
    )
    RETURNING * INTO rec;

    RETURN finance.cod_custody_json(rec);
EXCEPTION WHEN unique_violation THEN
    RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.record_cod_collection(subject uuid, target_order bigint, request_key uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.unadjusted_inspected_wallet_refund_candidate(target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
DECLARE
  o commerce.refund_order_facts%ROWTYPE; i commerce.refund_line_facts%ROWTYPE; r commerce.refund_inspection_facts%ROWTYPE;
  coupon promotions.order_redemptions%ROWTYPE; has_coupon boolean;
  h finance.journal_entries%ROWTYPE; s finance.journal_entries%ROWTYPE;
  t finance.order_commission_terms%ROWTYPE; return_snapshot jsonb; ver text; posting_snapshot jsonb;
  customer_acc bigint; merchant_acc bigint; revenue_acc bigint; escrow_acc bigint;
  merchant_id bigint; merchant_person bigint; fee bigint; net bigint; n bigint;
BEGIN
  IF EXISTS(SELECT FROM commerce.order_item_removal_proposals p
    JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted
    WHERE p.order_id=target_order) THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO o FROM commerce.refund_order_facts WHERE id=target_order;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO i FROM commerce.refund_line_facts WHERE order_id=target_order AND item_id=target_item;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO r FROM commerce.refund_inspection_facts WHERE order_id=target_order AND item_id=target_item;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO coupon FROM promotions.order_redemptions WHERE order_id=target_order;
  has_coupon:=FOUND;
  IF o.status<>'completed' OR o.total_minor<=0 OR r.condition IS DISTINCT FROM 'apparently_intact'
    OR r.inspected_at IS NULL OR r.quantity<>i.quantity
    OR (NOT has_coupon AND i.line_total_minor<>o.total_minor)
    OR EXISTS (SELECT FROM commerce.refund_line_facts WHERE order_id=target_order
      AND (unit_price_minor::numeric*quantity<>line_total_minor OR (item_id<>target_item AND line_total_minor<>0)))
    OR finance.order_payment_source(target_order) IS DISTINCT FROM 'wallet'
  THEN RETURN '409'::jsonb; END IF;
  -- A full return of one line requires no allocation across items. Refund
  -- only the original net payment. Coupon eligibility today is irrelevant.
  IF has_coupon AND (
    (SELECT count(*) FROM commerce.refund_line_facts WHERE order_id=target_order)<>1
    OR coupon.store_id IS DISTINCT FROM o.store_id OR coupon.currency IS DISTINCT FROM o.currency
    OR NOT EXISTS (SELECT FROM promotions.coupons c WHERE c.id=coupon.coupon_id
      AND c.store_id=o.store_id AND c.code=coupon.code)
    OR coupon.funding_source IS DISTINCT FROM 'merchant' OR coupon.released_at IS NOT NULL
    OR coupon.subtotal_minor IS DISTINCT FROM i.line_total_minor
    OR coupon.final_total_minor IS DISTINCT FROM o.total_minor
    OR coupon.discount_minor::numeric IS DISTINCT FROM coupon.subtotal_minor::numeric-o.total_minor
    OR coupon.discount_minor IS DISTINCT FROM CASE
      WHEN coupon.discount_type='fixed_minor' THEN least(coupon.discount_value,coupon.subtotal_minor)
      WHEN coupon.discount_type='percent_bps' AND coupon.discount_value BETWEEN 1 AND 10000
        THEN least(promotions.percent_discount_minor(coupon.subtotal_minor,coupon.discount_value),coupon.subtotal_minor)
      ELSE NULL END
  ) THEN RETURN '409'::jsonb; END IF;
  return_snapshot:=finance.return_evidence_snapshot(target_order,target_item);
  IF return_snapshot IS NULL OR NOT EXISTS (SELECT FROM finance.return_evidence_attestations a
    WHERE a.order_id=target_order AND a.item_id=target_item
      AND a.evidence_version=finance.return_evidence_version(return_snapshot) AND a.snapshot=return_snapshot)
  THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO t FROM finance.order_commission_terms WHERE order_id=target_order;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  IF t.source<>'preview_agreement' OR NOT EXISTS (
    SELECT FROM finance.store_agreement_versions v
    JOIN finance.agreement_activations a ON a.version_id=v.id
    WHERE v.id=t.agreement_version_id AND v.scope='synthetic_preview'
      AND v.store_id=o.store_id AND v.currency=o.currency AND v.commission_bps=t.commission_bps
      AND v.payment_mode='wallet' AND v.collector='platform' AND v.rounding='truncate_minor'
      AND v.commission_basis='order_total' AND a.effective @> t.captured_at
  ) THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO h FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO s FROM finance.journal_entries WHERE idempotency_key='order_settle:'||target_order::text;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  IF h.reference_type<>'order_hold' OR h.reference_id<>target_order OR h.currency<>o.currency
    OR h.amount_minor<>o.total_minor OR s.reference_type<>'order_settle' OR s.reference_id<>target_order
    OR s.currency<>o.currency OR s.amount_minor<>o.total_minor
    OR s.settled_commission_bps IS DISTINCT FROM t.commission_bps
    OR EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_release:'||target_order::text)
  THEN RETURN '409'::jsonb; END IF;
  fee:=trunc(o.total_minor::numeric*t.commission_bps::numeric/10000)::bigint;
  net:=o.total_minor-fee;
  SELECT id INTO customer_acc FROM finance.accounts WHERE owner_type='customer'
    AND owner_id=o.customer_person_id AND account_kind='available' AND currency=o.currency;
  SELECT id INTO escrow_acc FROM finance.accounts WHERE owner_type='platform'
    AND owner_id=0 AND account_kind='escrow' AND currency=o.currency;
  -- Debit the beneficiary actually credited by the original settlement.
  SELECT a.id,a.owner_id INTO merchant_acc,merchant_id FROM finance.postings p
    JOIN finance.accounts a ON a.id=p.account_id
    WHERE p.entry_id=s.id AND p.amount_minor=net AND a.owner_type='merchant'
      AND a.account_kind='available' AND a.currency=o.currency
      AND a.owner_id=(SELECT so.merchant_id FROM merchants.store_owners so WHERE so.store_id=o.store_id);
  SELECT person_id INTO merchant_person FROM merchants.merchants WHERE id=merchant_id;
  IF merchant_person IS NULL THEN RETURN '409'::jsonb; END IF;
  IF fee>0 THEN
    SELECT id INTO revenue_acc FROM finance.accounts WHERE owner_type='platform'
      AND owner_id=0 AND account_kind='revenue' AND currency=o.currency;
  END IF;
  IF customer_acc IS NULL OR escrow_acc IS NULL OR merchant_acc IS NULL OR (fee>0 AND revenue_acc IS NULL)
    OR (SELECT count(*) FROM finance.postings WHERE entry_id=h.id)<>2
    OR NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=h.id AND account_id=customer_acc AND amount_minor=-o.total_minor)
    OR NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=h.id AND account_id=escrow_acc AND amount_minor=o.total_minor)
    OR (SELECT count(*) FROM finance.postings WHERE entry_id=s.id)<>(2+(CASE WHEN fee>0 THEN 1 ELSE 0 END))
    OR NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=s.id AND account_id=escrow_acc AND amount_minor=-o.total_minor)
    OR NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=s.id AND account_id=merchant_acc AND amount_minor=net)
    OR (fee>0 AND NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=s.id AND account_id=revenue_acc AND amount_minor=fee))
  THEN RETURN '409'::jsonb; END IF;
  SELECT jsonb_agg(jsonb_build_array(p.entry_id,p.account_id,p.amount_minor,a.owner_type,a.owner_id,a.account_kind,a.currency)
                   ORDER BY p.entry_id,p.account_id)
    INTO posting_snapshot FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
    WHERE p.entry_id IN(h.id,s.id);
  ver:=finance.return_evidence_version(jsonb_build_object('return',return_snapshot,'terms',to_jsonb(t),
       'hold',to_jsonb(h),'settlement',to_jsonb(s),'postings',posting_snapshot,
       'merchantId',merchant_id,'merchantPerson',merchant_person,'customerPerson',o.customer_person_id)
       || CASE WHEN has_coupon THEN jsonb_build_object('coupon',to_jsonb(coupon),
            'line',jsonb_build_array(i.item_id,i.unit_price_minor,i.quantity,i.line_total_minor))
          ELSE '{}'::jsonb END);
  IF (SELECT balance_minor::numeric+o.total_minor FROM finance.accounts WHERE id=customer_acc)>9007199254740991
    OR (SELECT balance_minor FROM finance.accounts WHERE id=merchant_acc)<net
    OR (fee>0 AND (SELECT balance_minor FROM finance.accounts WHERE id=revenue_acc)<fee)
  THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('status','eligible','orderId',o.id,'itemId',i.item_id,'currency',o.currency,
    'amountMinor',o.total_minor,'walletMinor',o.total_minor,'cashMinor',0,'merchantMinor',net,'platformMinor',fee,'holdEntryId',h.id,
    'settlementEntryId',s.id,'evidenceVersion',ver,'customerAccount',customer_acc,
    'merchantAccount',merchant_acc,'revenueAccount',revenue_acc,'merchantNet',net,'fee',fee,
    'customerPerson',o.customer_person_id,'merchantPerson',merchant_person);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.unadjusted_inspected_wallet_refund_candidate(target_order bigint, target_item bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.unadjusted_partial_inspected_wallet_refund_candidate(target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
DECLARE
  o commerce.refund_order_facts%ROWTYPE; i commerce.refund_line_facts%ROWTYPE; r commerce.refund_inspection_facts%ROWTYPE;
  coupon promotions.order_redemptions%ROWTYPE; has_coupon boolean;
  h finance.journal_entries%ROWTYPE; s finance.journal_entries%ROWTYPE;
  t finance.order_commission_terms%ROWTYPE; return_snapshot jsonb; ver text; posting_snapshot jsonb;
  customer_acc bigint; merchant_acc bigint; revenue_acc bigint; escrow_acc bigint;
  merchant_id bigint; merchant_person bigint; fee bigint; net bigint; amount bigint;
  line_count bigint; line_sum numeric; line_offset numeric; line_net bigint; line_snapshot jsonb; original_fee bigint; exact_lines boolean;
BEGIN
  IF EXISTS(SELECT FROM commerce.order_item_removal_proposals p
    JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted
    WHERE p.order_id=target_order) THEN RETURN '409'::jsonb; END IF;
  IF EXISTS(SELECT FROM commerce.refund_measured_orders WHERE order_id=target_order) THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO o FROM commerce.refund_order_facts WHERE id=target_order;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO i FROM commerce.refund_line_facts WHERE order_id=target_order AND item_id=target_item;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO r FROM commerce.refund_inspection_facts WHERE order_id=target_order AND item_id=target_item;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT count(*),coalesce(sum(line_total_minor::numeric),0),
    coalesce(sum(line_total_minor::numeric) FILTER (WHERE item_id<target_item),0),
    jsonb_agg(jsonb_build_array(item_id,unit_price_minor,quantity,line_total_minor) ORDER BY item_id),
    bool_and(unit_price_minor::numeric*quantity=line_total_minor)
    INTO line_count,line_sum,line_offset,line_snapshot,exact_lines FROM commerce.refund_line_facts WHERE order_id=target_order;
  SELECT * INTO coupon FROM promotions.order_redemptions WHERE order_id=target_order;
  has_coupon:=FOUND;
  IF o.status<>'completed' OR o.total_minor<=0 OR r.condition IS DISTINCT FROM 'apparently_intact'
    OR r.inspected_at IS NULL OR r.quantity>i.quantity OR i.line_total_minor<=0
    OR exact_lines IS DISTINCT FROM true
    OR (NOT has_coupon AND (line_sum<>o.total_minor OR (r.quantity=i.quantity AND i.line_total_minor=o.total_minor)))
    OR (has_coupon AND ((line_count=1 AND r.quantity=i.quantity) OR line_sum<=0
      OR coupon.store_id IS DISTINCT FROM o.store_id OR coupon.currency IS DISTINCT FROM o.currency
      OR coupon.funding_source IS DISTINCT FROM 'merchant' OR coupon.released_at IS NOT NULL
      OR coupon.subtotal_minor IS DISTINCT FROM line_sum OR coupon.final_total_minor IS DISTINCT FROM o.total_minor
      OR coupon.discount_minor::numeric IS DISTINCT FROM coupon.subtotal_minor::numeric-o.total_minor
      OR NOT EXISTS (SELECT FROM promotions.coupons c WHERE c.id=coupon.coupon_id
        AND c.store_id=o.store_id AND c.code=coupon.code)
      OR coupon.discount_minor IS DISTINCT FROM CASE
        WHEN coupon.discount_type='fixed_minor' THEN least(coupon.discount_value,coupon.subtotal_minor)
        WHEN coupon.discount_type='percent_bps' AND coupon.discount_value BETWEEN 1 AND 10000
          THEN least(promotions.percent_discount_minor(coupon.subtotal_minor,coupon.discount_value),coupon.subtotal_minor)
        ELSE NULL END))
    OR finance.order_payment_source(target_order) IS DISTINCT FROM 'wallet'
  THEN RETURN '409'::jsonb; END IF;
  return_snapshot:=finance.return_evidence_snapshot(target_order,target_item);
  IF return_snapshot IS NULL OR NOT EXISTS (SELECT FROM finance.return_evidence_attestations a
    WHERE a.order_id=target_order AND a.item_id=target_item
      AND a.evidence_version=finance.return_evidence_version(return_snapshot) AND a.snapshot=return_snapshot)
  THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO t FROM finance.order_commission_terms WHERE order_id=target_order;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  IF t.source<>'preview_agreement' OR NOT EXISTS (
    SELECT FROM finance.store_agreement_versions v
    JOIN finance.agreement_activations a ON a.version_id=v.id
    WHERE v.id=t.agreement_version_id AND v.scope='synthetic_preview'
      AND v.store_id=o.store_id AND v.currency=o.currency AND v.commission_bps=t.commission_bps
      AND v.payment_mode='wallet' AND v.collector='platform' AND v.rounding='truncate_minor'
      AND v.commission_basis='order_total' AND a.effective @> t.captured_at
  ) THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO h FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO s FROM finance.journal_entries WHERE idempotency_key='order_settle:'||target_order::text;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  IF h.reference_type<>'order_hold' OR h.reference_id<>target_order OR h.currency<>o.currency
    OR h.amount_minor<>o.total_minor OR s.reference_type<>'order_settle' OR s.reference_id<>target_order
    OR s.currency<>o.currency OR s.amount_minor<>o.total_minor
    OR s.settled_commission_bps IS DISTINCT FROM t.commission_bps
    OR EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_release:'||target_order::text)
  THEN RETURN '409'::jsonb; END IF;
  original_fee:=trunc(o.total_minor::numeric*t.commission_bps::numeric/10000)::bigint;
  fee:=original_fee;
  net:=o.total_minor-fee;
  SELECT id INTO customer_acc FROM finance.accounts WHERE owner_type='customer'
    AND owner_id=o.customer_person_id AND account_kind='available' AND currency=o.currency;
  SELECT id INTO escrow_acc FROM finance.accounts WHERE owner_type='platform'
    AND owner_id=0 AND account_kind='escrow' AND currency=o.currency;
  -- Debit the beneficiary actually credited by the original settlement.
  SELECT a.id,a.owner_id INTO merchant_acc,merchant_id FROM finance.postings p
    JOIN finance.accounts a ON a.id=p.account_id
    WHERE p.entry_id=s.id AND p.amount_minor=net AND a.owner_type='merchant'
      AND a.account_kind='available' AND a.currency=o.currency;
  SELECT person_id INTO merchant_person FROM merchants.merchants WHERE id=merchant_id;
  IF merchant_person IS NULL THEN RETURN '409'::jsonb; END IF;
  IF fee>0 THEN
    SELECT id INTO revenue_acc FROM finance.accounts WHERE owner_type='platform'
      AND owner_id=0 AND account_kind='revenue' AND currency=o.currency;
  END IF;
  IF customer_acc IS NULL OR escrow_acc IS NULL OR merchant_acc IS NULL OR (fee>0 AND revenue_acc IS NULL)
    OR (SELECT count(*) FROM finance.postings WHERE entry_id=h.id)<>2
    OR NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=h.id AND account_id=customer_acc AND amount_minor=-o.total_minor)
    OR NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=h.id AND account_id=escrow_acc AND amount_minor=o.total_minor)
    OR (SELECT count(*) FROM finance.postings WHERE entry_id=s.id)<>(2+(CASE WHEN fee>0 THEN 1 ELSE 0 END))
    OR NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=s.id AND account_id=escrow_acc AND amount_minor=-o.total_minor)
    OR NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=s.id AND account_id=merchant_acc AND amount_minor=net)
    OR (fee>0 AND NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=s.id AND account_id=revenue_acc AND amount_minor=fee))
  THEN RETURN '409'::jsonb; END IF;
  SELECT jsonb_agg(jsonb_build_array(p.entry_id,p.account_id,p.amount_minor,a.owner_type,a.owner_id,a.account_kind,a.currency)
                   ORDER BY p.entry_id,p.account_id)
    INTO posting_snapshot FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
    WHERE p.entry_id IN(h.id,s.id);
  ver:=finance.return_evidence_version(jsonb_build_object('return',return_snapshot,'terms',to_jsonb(t),
       'hold',to_jsonb(h),'settlement',to_jsonb(s),'postings',posting_snapshot,
       'merchantId',merchant_id,'merchantPerson',merchant_person,'customerPerson',o.customer_person_id)
       || CASE WHEN line_count>1 THEN jsonb_build_object('lines',line_snapshot) ELSE '{}'::jsonb END
       || CASE WHEN has_coupon THEN jsonb_build_object('coupon',to_jsonb(coupon),'lines',line_snapshot) ELSE '{}'::jsonb END);
  -- Allocate captured net payment by cumulative gross value in item-id order.
  -- Adjacent line boundaries share the same rounded value, preserving the total.
  IF has_coupon THEN
    line_net:=(div(o.total_minor::numeric*(line_offset+i.line_total_minor),line_sum)
               -div(o.total_minor::numeric*line_offset,line_sum))::bigint;
    line_offset:=div(o.total_minor::numeric*line_offset,line_sum);
    amount:=div(line_net::numeric*r.quantity,i.quantity)::bigint;
  ELSE
    amount:=i.unit_price_minor*r.quantity;
  END IF;
  -- Allocate the original settled commission using the same net boundaries.
  fee:=(div(original_fee::numeric*(line_offset+amount),o.total_minor::numeric)
       -div(original_fee::numeric*line_offset,o.total_minor::numeric))::bigint;
  net:=amount-fee;
  IF amount<=0 OR net<0 OR fee<0 OR fee>amount THEN RETURN '409'::jsonb; END IF;
  IF (SELECT balance_minor::numeric+amount FROM finance.accounts WHERE id=customer_acc)>9007199254740991
    OR (SELECT balance_minor FROM finance.accounts WHERE id=merchant_acc)<net
    OR (fee>0 AND (SELECT balance_minor FROM finance.accounts WHERE id=revenue_acc)<fee)
  THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('status','eligible','orderId',o.id,'itemId',i.item_id,'currency',o.currency,
    'soldQuantity',i.quantity,'returnedQuantity',r.quantity,'amountMinor',amount,'walletMinor',amount,'cashMinor',0,'merchantMinor',net,'platformMinor',fee,'holdEntryId',h.id,
    'settlementEntryId',s.id,'evidenceVersion',ver,'customerAccount',customer_acc,
    'merchantAccount',merchant_acc,'revenueAccount',revenue_acc,'merchantNet',net,'fee',fee,
    'customerPerson',o.customer_person_id,'merchantPerson',merchant_person);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.unadjusted_partial_inspected_wallet_refund_candidate(target_order bigint, target_item bigint) FROM PUBLIC;

-- Payment-source evidence remains valid after collection and settlement. Cancellation
-- has a separate, stricter eligibility rule and must not be used as a source test.
-- +goose StatementBegin
CREATE FUNCTION finance.order_payment_terms_evidence(target_order bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT EXISTS (
  SELECT FROM commerce.orders o JOIN finance.order_commission_terms c ON c.order_id=o.id
  LEFT JOIN finance.store_agreement_versions v ON v.id=c.agreement_version_id
  WHERE o.id=target_order AND (
   (c.agreement_version_id IS NULL AND c.source IN ('preview_configured','preview_default')
    AND NOT EXISTS(SELECT FROM finance.order_tenders t WHERE t.order_id=o.id))
   OR (v.id IS NOT NULL AND v.store_id=o.store_id AND v.currency=o.currency
    AND v.commission_bps=c.commission_bps AND v.payment_mode=coalesce(
     (SELECT t.mode FROM finance.order_tenders t WHERE t.order_id=o.id),'wallet')))
   AND NOT EXISTS (
    SELECT FROM finance.order_tenders t LEFT JOIN finance.order_tender_splits s ON s.order_id=t.order_id
    WHERE t.order_id=o.id AND (
     (t.mode='mixed' AND (s.order_id IS NULL OR s.currency<>o.currency OR s.wallet_minor::numeric+s.cash_minor<>o.total_minor))
     OR (t.mode<>'mixed' AND s.order_id IS NOT NULL)))
   AND NOT EXISTS (SELECT FROM finance.order_tender_splits s WHERE s.order_id=o.id
    AND NOT EXISTS (SELECT FROM finance.order_tenders t WHERE t.order_id=o.id AND t.mode='mixed'))
 );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.order_payment_terms_evidence(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.order_payment_source(target_order bigint) RETURNS text
 LANGUAGE plpgsql STABLE SET search_path TO 'pg_catalog' AS $$
DECLARE o commerce.orders%ROWTYPE; t record; total bigint; c finance.cod_custody%ROWTYPE;
BEGIN
 SELECT * INTO o FROM commerce.orders WHERE id=target_order;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT total_minor INTO total FROM commerce.effective_order_economics WHERE order_id=target_order;
 SELECT * INTO t FROM finance.effective_order_tender(target_order);
 IF total IS NULL OR total<=0 OR NOT finance.order_payment_terms_evidence(target_order)
   OR NOT finance.order_item_adjustment_evidence(target_order)
   OR NOT promotions.order_item_adjustment_evidence(target_order)
   OR EXISTS(SELECT FROM finance.journal_entries WHERE idempotency_key='order_release:'||target_order::text
       OR (reference_id=target_order AND reference_type='order_release'))
 THEN RETURN NULL; END IF;
 SELECT * INTO c FROM finance.cod_custody WHERE order_id=target_order;
 IF FOUND THEN
  IF c.currency<>o.currency OR c.store_id<>o.store_id OR c.amount_minor<>t.cash_minor
    OR NOT finance.cod_source_postings_evidence(target_order) THEN RETURN NULL; END IF;
  IF t.mode='mixed' AND c.status='collected' AND o.delivery_source='bthwani'
    AND finance.platform_cash_selected(target_order)
    AND finance.mixed_wallet_hold_evidence(target_order)
    AND EXISTS(SELECT FROM finance.cod_reservations r WHERE r.order_id=target_order
     AND r.captain_person_id=c.captain_person_id AND r.state='collected'
     AND r.currency=c.currency AND r.amount_minor=c.amount_minor)
  THEN RETURN 'mixed'; END IF;
  IF t.mode='cash' AND ((c.status='handed_over' AND o.delivery_source IS DISTINCT FROM 'bthwani')
    OR (c.status='collected' AND o.delivery_source='bthwani' AND finance.platform_cash_selected(target_order)
      AND EXISTS(SELECT FROM finance.cod_reservations r WHERE r.order_id=target_order
       AND r.captain_person_id=c.captain_person_id AND r.state='collected'
       AND r.currency=c.currency AND r.amount_minor=c.amount_minor)))
    AND NOT EXISTS(SELECT FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text)
  THEN RETURN 'cash'; END IF;
  RETURN NULL;
 END IF;
 IF t.mode='wallet' AND finance.order_item_held_minor(target_order)=t.wallet_minor THEN RETURN 'wallet'; END IF;
 -- Legacy wallet holds can predate fenced payment attempts.
 IF t.mode='wallet' AND NOT EXISTS(SELECT FROM commerce.order_item_removal_proposals p
   JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted WHERE p.order_id=target_order)
   AND finance.wallet_order_transfer_evidence(target_order,false) THEN RETURN 'wallet'; END IF;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.order_payment_source(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.order_tender_for_party(subject uuid, target_order bigint, target_store bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE s record; state text;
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
  SELECT * INTO s FROM finance.effective_order_tender(target_order) WHERE mode='mixed';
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
  RETURN jsonb_build_object('walletMinor',s.wallet_minor,'cashMinor',s.cash_minor,'currency',(SELECT currency FROM commerce.orders WHERE id=target_order),'state',state);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.order_tender_for_party(subject uuid, target_order bigint, target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.read_active_order_payment(subject uuid, target_order bigint, request_key uuid) RETURNS bigint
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
  IF EXISTS(SELECT FROM commerce.order_item_removal_proposals p JOIN commerce.order_item_removal_decisions d
     ON d.proposal_id=p.id AND d.accepted WHERE p.order_id=o.id) THEN
    IF o.status IN ('cancelled','rejected') OR NOT finance.order_item_hold_evidence(o.id)
      OR NOT finance.order_item_adjustment_evidence(o.id)
      OR EXISTS(SELECT FROM finance.journal_entries WHERE idempotency_key IN ('order_release:'||o.id::text,'order_settle:'||o.id::text))
      OR NOT EXISTS(SELECT FROM finance.order_payment_attempts WHERE request_id=request_key AND order_id=o.id)
    THEN RETURN -1; END IF;
    RETURN (SELECT hold_entry_id FROM finance.order_payment_attempts WHERE request_id=request_key AND order_id=o.id);
  END IF;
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

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.read_order_payment_attempt(subject uuid, target_order bigint, request_key uuid) RETURNS jsonb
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
  IF EXISTS(SELECT FROM commerce.order_item_removal_proposals p JOIN commerce.order_item_removal_decisions d
     ON d.proposal_id=p.id AND d.accepted WHERE p.order_id=o.id) THEN
    IF NOT finance.order_item_hold_evidence(o.id) OR NOT finance.order_item_adjustment_evidence(o.id)
      THEN RETURN '503'::jsonb; END IF;
    SELECT * INTO x FROM finance.journal_entries WHERE idempotency_key='order_release:'||o.id::text;
    SELECT * INTO s FROM finance.journal_entries WHERE idempotency_key='order_settle:'||o.id::text;
    IF (x.id IS NOT NULL AND NOT (CASE WHEN EXISTS(SELECT FROM finance.order_tender_splits WHERE order_id=o.id)
        THEN finance.mixed_wallet_release_evidence(o.id) ELSE finance.wallet_order_transfer_evidence(o.id,true) END))
      OR (s.id IS NOT NULL AND NOT finance.has_verified_order_payment(o.id))
      OR (x.id IS NOT NULL AND s.id IS NOT NULL) THEN RETURN '503'::jsonb; END IF;
    state:=CASE WHEN x.id IS NOT NULL THEN 'released' WHEN s.id IS NOT NULL THEN 'settled' ELSE 'held' END;
    RETURN jsonb_build_object('orderId',o.id,'requestId',a.request_id,'state',state,
      'terms',jsonb_build_object('revision',a.order_revision::text,'totalMinor',a.amount_minor,'currency',a.currency),
      'holdEntryId',a.hold_entry_id,'releaseEntryId',x.id,'settlementEntryId',s.id);
  END IF;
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


-- Reject contradictory payment evidence during Captain pay capture.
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
       OR EXISTS (SELECT FROM finance.synthetic_captain_earnings WHERE order_id = target)
    THEN RETURN; END IF;
    payment_source := finance.order_payment_source(target);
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
        IF payment_source IS NULL THEN RETURN; END IF;
        IF EXISTS (SELECT FROM finance.order_commission_terms t JOIN finance.store_agreement_versions v
            ON v.id = t.agreement_version_id AND v.scope = 'synthetic_preview' WHERE t.order_id = target) THEN
            RAISE EXCEPTION 'Current Captain assignment evidence required' USING ERRCODE = '23514';
        END IF;
        RETURN;
    END IF;
    IF payment_source IS NULL THEN
        -- An absent payment has no earning yet. Contradictory payment evidence
        -- must abort the delivery event so it can be reviewed.
        IF (EXISTS (SELECT FROM finance.journal_entries WHERE reference_id=target AND reference_type='order_hold')
          AND NOT (finance.wallet_order_transfer_evidence(target,false) OR finance.mixed_wallet_hold_evidence(target)))
          OR EXISTS (SELECT FROM finance.cod_custody WHERE order_id=target) THEN
            RAISE EXCEPTION 'Verified payment postings required for Captain pay, order %',target USING ERRCODE='23514';
        END IF;
        RETURN;
    END IF;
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
