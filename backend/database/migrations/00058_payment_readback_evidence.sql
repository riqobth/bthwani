-- +goose Up
-- A payment receipt requires the original balanced postings as well as its journal header.
-- These private checks also reject incomplete or contradictory historical evidence.
-- +goose StatementBegin
CREATE FUNCTION finance.wallet_order_transfer_evidence(target_order bigint, is_release boolean) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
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

-- +goose StatementBegin
CREATE FUNCTION finance.order_settlement_postings_evidence(target_order bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 WITH basis AS (
   SELECT o.id,o.currency,o.total_minor,e.id AS entry_id,e.settled_commission_bps AS bps,
     coalesce(t.wallet_minor,o.total_minor) AS wallet_minor,coalesce(t.cash_minor,0) AS cash_minor
   FROM commerce.orders o JOIN finance.journal_entries e ON e.idempotency_key='order_settle:'||o.id::text
     AND e.reference_type='order_settle' AND e.reference_id=o.id AND e.currency=o.currency AND e.amount_minor=o.total_minor
   JOIN finance.order_commission_terms terms ON terms.order_id=o.id AND terms.commission_bps=e.settled_commission_bps
   LEFT JOIN finance.order_tender_splits t ON t.order_id=o.id
   WHERE o.id=target_order AND (t.order_id IS NULL OR t.currency=o.currency)
     AND e.settled_commission_bps BETWEEN 0 AND 5000
     AND coalesce(t.wallet_minor,o.total_minor)::numeric+coalesce(t.cash_minor,0)=o.total_minor
 ), expected AS (
   SELECT *,trunc(total_minor::numeric*bps/10000)::bigint AS fee FROM basis
 )
 SELECT EXISTS (
   SELECT FROM expected e WHERE
     (SELECT count(*) FROM finance.postings WHERE entry_id=e.entry_id)=
       2+CASE WHEN e.fee>0 THEN 1 ELSE 0 END+CASE WHEN e.cash_minor>0 THEN 1 ELSE 0 END
     AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
       WHERE p.entry_id=e.entry_id AND p.amount_minor=-e.wallet_minor AND a.owner_type='platform'
       AND a.owner_id=0 AND a.account_kind='escrow' AND a.currency=e.currency)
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
REVOKE ALL ON FUNCTION finance.wallet_order_transfer_evidence(bigint,boolean),
 finance.order_settlement_postings_evidence(bigint) FROM PUBLIC;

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
