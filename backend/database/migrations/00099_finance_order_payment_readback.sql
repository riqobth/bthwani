-- +goose Up
SET LOCAL check_function_bodies = off;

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
