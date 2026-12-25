-- +goose Up
-- A mixed order has one immutable split. Wallet holds and cash custody retain
-- their existing ledger and assignment owners.
ALTER TABLE finance.store_agreement_versions
  DROP CONSTRAINT store_agreement_versions_payment_mode_check,
  ADD CONSTRAINT store_agreement_versions_payment_mode_check
    CHECK (payment_mode IN ('wallet','cash','mixed'));
ALTER TABLE finance.order_tenders
  DROP CONSTRAINT order_tenders_mode_check,
  ADD CONSTRAINT order_tenders_mode_check CHECK (mode IN ('cash','mixed'));
CREATE TABLE finance.order_tender_splits (
  order_id bigint PRIMARY KEY REFERENCES finance.order_tenders(order_id),
  wallet_minor bigint NOT NULL CHECK (wallet_minor BETWEEN 1 AND 9007199254740991),
  cash_minor bigint NOT NULL CHECK (cash_minor BETWEEN 1 AND 9007199254740991),
  currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$')
);
CREATE TRIGGER immutable_order_tender_split BEFORE UPDATE OR DELETE ON finance.order_tender_splits
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
REVOKE ALL ON finance.order_tender_splits FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.mixed_wallet_hold_evidence(target_order bigint)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION finance.mixed_wallet_hold_evidence(bigint) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.mixed_wallet_held(target_order bigint)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
  SELECT finance.mixed_wallet_hold_evidence(target_order) AND NOT EXISTS (
    SELECT FROM finance.journal_entries WHERE idempotency_key='order_release:'||target_order::text);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.mixed_wallet_held(bigint) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.platform_cash_selected(target_order bigint)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
  SELECT EXISTS (
    SELECT FROM finance.order_tenders s JOIN commerce.orders o ON o.id=s.order_id
    JOIN finance.order_commission_terms t ON t.order_id=o.id
    JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id
    WHERE s.order_id=target_order AND o.delivery_source='bthwani'
      AND o.handover_method='delivery' AND o.total_minor>0
      AND v.scope='synthetic_preview' AND v.currency=o.currency
      AND ((s.mode='cash' AND v.payment_mode='cash') OR
           (s.mode='mixed' AND v.payment_mode='mixed' AND finance.mixed_wallet_held(o.id)))
  );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.create_order_with_mixed_tender(
  subject uuid,target_store bigint,request_key uuid,item_ids bigint[],quantities integer[],
  handover_method text,service_area_id bigint,delivery_address text,recipient_name text,
  requested_source text,pickup_branch uuid,pickup_revision bigint,coupon_code text,
  risk_confirmed boolean,lat double precision,lon double precision,saved_address bigint,wallet_minor bigint
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE person bigint; existing bigint; result bigint; ord commerce.orders%ROWTYPE;
  split finance.order_tender_splits%ROWTYPE; mode text; qualification jsonb; required boolean;
  old_address bigint;
BEGIN
  IF handover_method IS DISTINCT FROM 'delivery' OR requested_source IS DISTINCT FROM 'bthwani'
    OR pickup_branch IS NOT NULL OR pickup_revision IS NOT NULL OR wallet_minor IS NULL
    OR wallet_minor NOT BETWEEN 1 AND 9007199254740991
    OR (lat IS NULL)<>(lon IS NULL) OR (lat IS NOT NULL AND NOT (lat BETWEEN -90 AND 90 AND lon BETWEEN -180 AND 180))
    OR (saved_address IS NOT NULL AND saved_address NOT BETWEEN 1 AND 9007199254740991)
  THEN RETURN -2; END IF;
  SELECT l.person_id INTO person FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
    WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
  IF NOT FOUND THEN RETURN -4; END IF;
  existing:=commerce.customer_order_request(subject,request_key);
  IF existing>0 THEN
    SELECT * INTO split FROM finance.order_tender_splits WHERE order_id=existing;
    IF NOT FOUND OR split.wallet_minor<>wallet_minor OR coalesce(risk_confirmed,false) IS DISTINCT FROM
      EXISTS (SELECT FROM commerce.cash_order_confirmations WHERE order_id=existing)
    THEN RETURN -1; END IF;
    SELECT * INTO ord FROM commerce.orders WHERE id=existing;
    SELECT address_id INTO old_address FROM commerce.order_saved_addresses WHERE order_id=existing;
    IF ord.delivery_latitude IS DISTINCT FROM lat OR ord.delivery_longitude IS DISTINCT FROM lon
      OR old_address IS DISTINCT FROM saved_address THEN RETURN -1; END IF;
  ELSE
    qualification:=commerce.customer_order_qualification(subject);
    IF qualification IS NULL THEN RETURN -4; END IF;
    required:=(qualification->>'verifiedSuccessfulOrderCount')::integer<3;
    IF required AND risk_confirmed IS NOT TRUE THEN RETURN -5; END IF;
    IF saved_address IS NOT NULL THEN
      PERFORM 1 FROM geography.customer_addresses a WHERE a.id=saved_address AND a.person_id=person
        AND a.service_area_id=create_order_with_mixed_tender.service_area_id AND a.address=delivery_address AND a.recipient_name=create_order_with_mixed_tender.recipient_name
        AND a.latitude IS NOT DISTINCT FROM lat AND a.longitude IS NOT DISTINCT FROM lon FOR SHARE;
      IF NOT FOUND THEN RETURN -1; END IF;
    END IF;
  END IF;
  result:=commerce.create_order_with_coupon(subject,target_store,request_key,item_ids,quantities,handover_method,
    service_area_id,delivery_address,recipient_name,requested_source,pickup_branch,pickup_revision,coupon_code);
  IF result<=0 THEN RETURN result; END IF;
  SELECT * INTO STRICT ord FROM commerce.orders WHERE id=result;
  SELECT v.payment_mode INTO mode FROM finance.order_commission_terms t
    JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id
    WHERE t.order_id=result AND v.scope='synthetic_preview' AND v.currency=ord.currency;
  IF mode IS DISTINCT FROM 'mixed' OR ord.total_minor<=wallet_minor
    OR ord.handover_method IS DISTINCT FROM 'delivery' OR ord.delivery_source IS DISTINCT FROM 'bthwani'
  THEN RAISE EXCEPTION 'Invalid mixed tender' USING ERRCODE='BT003'; END IF;
  IF existing>0 THEN
    IF split.cash_minor<>ord.total_minor-wallet_minor OR split.currency<>ord.currency THEN
      RAISE EXCEPTION 'Conflicting mixed tender' USING ERRCODE='BT003'; END IF;
  ELSE
    INSERT INTO finance.order_tenders(order_id,mode) VALUES(result,'mixed');
    INSERT INTO finance.order_tender_splits VALUES(result,wallet_minor,ord.total_minor-wallet_minor,ord.currency);
    IF risk_confirmed IS TRUE THEN
      INSERT INTO commerce.cash_order_confirmations(order_id,required_at_creation) VALUES(result,required);
    END IF;
    IF saved_address IS NOT NULL THEN
      INSERT INTO commerce.order_saved_addresses VALUES(result,saved_address);
    END IF;
    IF lat IS NOT NULL THEN
      UPDATE commerce.orders SET delivery_latitude=lat,delivery_longitude=lon WHERE id=result;
    END IF;
  END IF;
  RETURN result;
EXCEPTION WHEN SQLSTATE 'BT003' THEN RETURN -1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_with_mixed_tender(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text,text,uuid,bigint,text,boolean,double precision,double precision,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.create_order_with_mixed_tender(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text,text,uuid,bigint,text,boolean,double precision,double precision,bigint,bigint) TO scope_runtime;

-- Mixed payment holds are created only by the fenced command. The request
-- records the reviewed total while the journal records the wallet share.
-- +goose StatementBegin
CREATE FUNCTION finance.hold_mixed_order_payment(
  subject uuid,target_order bigint,request_key uuid,expected_revision bigint,
  expected_amount bigint,expected_currency text
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.hold_mixed_order_payment(uuid,bigint,uuid,bigint,bigint,text) FROM PUBLIC,scope_runtime;

-- Mixed payment lifecycle

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.hold_order_payment(subject uuid, target_order bigint, request_key uuid)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.hold_order_payment_fenced(
  subject uuid,target_order bigint,request_key uuid,expected_revision bigint,expected_amount bigint,expected_currency text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.release_order_hold(subject uuid, target_order bigint)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.reserve_platform_cod(target_order bigint,captain bigint,revision bigint)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE ord commerce.orders%ROWTYPE; funded bigint; earned bigint; fbal bigint; ebal bigint;
  favail numeric; eavail numeric; fpart bigint; epart bigint; cash_due bigint;
BEGIN
  IF NOT finance.platform_cash_selected(target_order) THEN RETURN false; END IF;
  SELECT * INTO STRICT ord FROM commerce.orders WHERE id=target_order;
  SELECT cash_minor INTO cash_due FROM finance.order_tender_splits WHERE order_id=target_order;
  cash_due:=coalesce(cash_due,ord.total_minor);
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

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.collect_platform_cod(captain bigint,target_order bigint,request_key uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE ord commerce.orders%ROWTYPE; res finance.cod_reservations%ROWTYPE;
  rec finance.cod_custody%ROWTYPE; clearing bigint; earned bigint; expense bigint; entry bigint;
  fpart bigint; epart bigint; fbal bigint; ebal bigint; cbal bigint; cash_due bigint;
BEGIN
  IF NOT finance.platform_cash_selected(target_order) THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO STRICT ord FROM commerce.orders WHERE id=target_order;
  SELECT cash_minor INTO cash_due FROM finance.order_tender_splits WHERE order_id=target_order;
  cash_due:=coalesce(cash_due,ord.total_minor);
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

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.order_payment_source(target_order bigint)
RETURNS text LANGUAGE plpgsql STABLE SET search_path=pg_catalog AS $$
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

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.settle_completed_order(
    subject uuid,
    target_store bigint,
    target_order bigint,
    commission_bps integer
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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


-- +goose StatementBegin
CREATE FUNCTION finance.mixed_wallet_release_evidence(target_order bigint)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION finance.mixed_wallet_release_evidence(bigint) FROM PUBLIC,scope_runtime;

-- Read projections verify the caller through the same role-scoped views used
-- by the order and Captain boards. Captains never receive the wallet share.
-- +goose StatementBegin
CREATE FUNCTION finance.order_tender_for_party(subject uuid,target_order bigint,target_store bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION finance.order_tender_for_party(uuid,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.order_tender_for_party(uuid,bigint,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.captain_order_cash_due(subject uuid,target_order bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
  SELECT jsonb_build_object('amountMinor',coalesce(s.cash_minor,o.total_minor),'currency',o.currency)
  FROM fulfillment.captain_board b JOIN commerce.orders o ON o.id=b.order_id
  LEFT JOIN finance.order_tender_splits s ON s.order_id=o.id
  WHERE b.provider_subject=subject AND b.order_id=target_order
    AND finance.platform_cash_selected(o.id);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.captain_order_cash_due(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.captain_order_cash_due(uuid,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.read_order_payment_attempt(subject uuid,target_order bigint,request_key uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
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

-- The custody amount is the cash to collect, including for mixed orders.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.list_captain_cod_custody(subject uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    actor bigint;
    balances_json jsonb;
    coverage_json jsonb;
    pending_json jsonb;
    records_json jsonb;
BEGIN
    SELECT c.person_id INTO actor
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id
    WHERE l.provider_subject = subject AND c.active = true
    FOR SHARE OF l, c;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;

    SELECT coalesce(jsonb_agg(
        jsonb_build_object(
            'currency', a.currency,
            'balanceMinor', a.balance_minor
        ) ORDER BY a.currency
    ), '[]'::jsonb)
    INTO balances_json
    FROM finance.accounts a
    WHERE a.owner_type = 'captain'
      AND a.owner_id = actor
      AND a.account_kind = 'escrow'
      AND a.balance_minor > 0;

    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'currency', q.currency, 'availableMinor', q.balance - q.reserved,
        'reservedMinor', q.reserved
    ) ORDER BY q.currency), '[]'::jsonb) INTO coverage_json
    FROM (
        SELECT a.currency, sum(a.balance_minor) AS balance, sum(finance.cod_reserved_minor(a.id)) AS reserved
        FROM finance.accounts a WHERE a.owner_type='captain' AND a.owner_id=actor
          AND a.account_kind IN ('available','earned') GROUP BY a.currency
    ) q;

    SELECT coalesce(jsonb_agg(
        jsonb_build_object(
            'orderId', p.id,
            'storeId', p.store_id,
            'currency', p.currency,
            'totalMinor', p.total_minor
        ) ORDER BY p.id DESC
    ), '[]'::jsonb)
    INTO pending_json
    FROM (
        SELECT o.id, o.store_id, o.currency, coalesce(s.cash_minor,o.total_minor) AS total_minor
        FROM fulfillment.deliveries d
        JOIN commerce.orders o ON o.id = d.order_id
        LEFT JOIN finance.order_tender_splits s ON s.order_id=o.id
        WHERE d.captain_id = actor
          AND d.stage = 'delivered'
          AND (o.delivery_source IS DISTINCT FROM 'bthwani' OR
               (finance.platform_cash_selected(o.id) AND EXISTS (
                 SELECT FROM finance.cod_reservations r WHERE r.order_id=o.id
                 AND r.captain_person_id=actor AND r.state='reserved')))
          AND o.total_minor > 0
          AND (s.order_id IS NOT NULL OR NOT EXISTS (
              SELECT 1 FROM finance.journal_entries je
              WHERE je.reference_type = 'order_hold' AND je.reference_id = o.id
          ))
          AND NOT EXISTS (
              SELECT 1 FROM finance.cod_custody cc
              WHERE cc.order_id = o.id
          )
        ORDER BY o.id DESC
        LIMIT 100
    ) p;

    SELECT coalesce(jsonb_agg(
        finance.cod_custody_json(r) ORDER BY r.collected_at DESC, r.order_id DESC
    ), '[]'::jsonb)
    INTO records_json
    FROM (
        SELECT * FROM finance.cod_custody
        WHERE captain_person_id = actor
        ORDER BY collected_at DESC, order_id DESC
        LIMIT 100
    ) r;

    RETURN jsonb_build_object(
        'balances', balances_json,
        'coverage', coverage_json,
        'pendingOrders', pending_json,
        'records', records_json
    );
END;
$$;
-- +goose StatementEnd

-- +goose Down
-- Forward recovery preserves splits and financial evidence.
