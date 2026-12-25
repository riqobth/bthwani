-- +goose Up
-- A successful payment intent and its hold commit together. Old holds have
-- no recorded request identity and must never be assigned one retroactively.
CREATE TABLE finance.order_payment_attempts (
  request_id uuid PRIMARY KEY CHECK (request_id <> '00000000-0000-0000-0000-000000000000'::uuid),
  order_id bigint NOT NULL UNIQUE REFERENCES commerce.orders(id),
  customer_person_id bigint NOT NULL REFERENCES identity.people(id),
  order_revision bigint NOT NULL CHECK (order_revision>0),
  amount_minor bigint NOT NULL CHECK (amount_minor BETWEEN 1 AND 9007199254740991),
  currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
  hold_entry_id bigint NOT NULL UNIQUE REFERENCES finance.journal_entries(id),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TRIGGER immutable_order_payment_attempt BEFORE UPDATE OR DELETE ON finance.order_payment_attempts
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
REVOKE ALL ON TABLE finance.order_payment_attempts FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.hold_order_payment_fenced(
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
REVOKE ALL ON FUNCTION finance.hold_order_payment(uuid,bigint,uuid) FROM PUBLIC,scope_runtime;
REVOKE ALL ON FUNCTION finance.hold_order_payment_fenced(uuid,bigint,uuid,bigint,bigint,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.hold_order_payment_fenced(uuid,bigint,uuid,bigint,bigint,text) TO scope_runtime;

-- Legacy clients can obtain an existing active hold, but cannot create one.
-- +goose StatementBegin
CREATE FUNCTION finance.read_active_order_payment(subject uuid,target_order bigint,request_key uuid)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION finance.read_active_order_payment(uuid,bigint,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.read_active_order_payment(uuid,bigint,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.read_order_payment_attempt(subject uuid,target_order bigint,request_key uuid)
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
REVOKE ALL ON FUNCTION finance.read_order_payment_attempt(uuid,bigint,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.read_order_payment_attempt(uuid,bigint,uuid) TO scope_runtime;

-- +goose Down
-- Forward recovery preserves financial evidence and the fenced writer.
