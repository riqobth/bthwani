SET ROLE scope_runtime;
DO $$
DECLARE
 subject uuid:='00000000-0000-4000-8000-000000000101';
 version text; receipt jsonb; replay jsonb; attestation jsonb;
BEGIN
 SELECT value->'attestation'->>'version' INTO version FROM jsonb_array_elements(
   finance.read_return_payment_evidence_page(subject,NULL,NULL,true)->'items')
   WHERE value->>'orderId'='900110';
 attestation:=finance.attest_return_coupon_evidence(subject,900110,900110,version,true);
 IF attestation->>'state' IS DISTINCT FROM 'recorded' THEN RAISE EXCEPTION 'Discounted return attestation failed: % / %',version,attestation; END IF;
 version:=finance.read_partial_inspected_wallet_refund(subject,900110,900110)->>'evidenceVersion';
 IF version IS NULL THEN RAISE EXCEPTION 'Discounted partial refund unavailable'; END IF;
 receipt:=finance.refund_partial_inspected_wallet_order(subject,900110,900110,
   '00000000-0000-4000-8000-000000000210',version,'partial_return_verified');
 replay:=finance.refund_partial_inspected_wallet_order(subject,900110,900110,
   '00000000-0000-4000-8000-000000000210',version,'partial_return_verified');
 IF receipt IS DISTINCT FROM replay OR receipt->>'amountMinor' IS DISTINCT FROM '175'
   OR receipt->>'merchantMinor' IS DISTINCT FROM '154' OR receipt->>'platformMinor' IS DISTINCT FROM '21'
 THEN RAISE EXCEPTION 'Discounted partial refund mismatch: %',receipt; END IF;
END $$;
RESET ROLE;
DO $$
BEGIN
 IF (SELECT count(*) FROM finance.journal_entries WHERE reference_type='order_refund' AND reference_id=900110)<>1
 OR (SELECT sum(p.amount_minor) FROM finance.postings p JOIN finance.journal_entries e ON e.id=p.entry_id
     WHERE e.reference_type='order_refund' AND e.reference_id=900110)<>0
 THEN RAISE EXCEPTION 'Discounted partial refund postings mismatch'; END IF;
END $$;
SET ROLE scope_runtime;
DO $$
DECLARE
 subject uuid:='00000000-0000-4000-8000-000000000101';
 item bigint; version text; receipt jsonb; replay jsonb; request uuid;
BEGIN
 FOR item IN 900111..900112 LOOP
   SELECT value->'attestation'->>'version' INTO version FROM jsonb_array_elements(
     finance.read_return_payment_evidence_page(subject,NULL,NULL,true)->'items')
     WHERE value->>'orderId'='900111' AND value->>'itemId'=item::text;
   IF finance.attest_return_coupon_evidence(subject,900111,item,version,true)->>'state' IS DISTINCT FROM 'recorded'
   THEN RAISE EXCEPTION 'Multi-line coupon attestation failed'; END IF;
   version:=finance.read_partial_inspected_wallet_refund(subject,900111,item)->>'evidenceVersion';
   IF version IS NULL THEN RAISE EXCEPTION 'Multi-line coupon refund unavailable for %',item; END IF;
   request:=('00000000-0000-4000-8000-'||lpad((item-900000+300)::text,12,'0'))::uuid;
   IF finance.refund_partial_inspected_wallet_order(subject,900111,item,request,repeat('0',64),'partial_return_verified')
      IS DISTINCT FROM '409'::jsonb THEN RAISE EXCEPTION 'Stale coupon evidence accepted'; END IF;
   receipt:=finance.refund_partial_inspected_wallet_order(subject,900111,item,request,version,'partial_return_verified');
   replay:=finance.refund_partial_inspected_wallet_order(subject,900111,item,request,version,'partial_return_verified');
   IF receipt IS DISTINCT FROM replay OR
     (item=900111 AND (receipt->>'amountMinor' IS DISTINCT FROM '174' OR receipt->>'platformMinor' IS DISTINCT FROM '21')) OR
     (item=900112 AND (receipt->>'amountMinor' IS DISTINCT FROM '89' OR receipt->>'platformMinor' IS DISTINCT FROM '11'))
   THEN RAISE EXCEPTION 'Multi-line allocation mismatch for %: %',item,receipt; END IF;
 END LOOP;
END $$;
RESET ROLE;
DO $$
BEGIN
 IF (SELECT count(*) FROM finance.journal_entries WHERE reference_type='order_refund' AND reference_id=900111)<>2
 OR (SELECT sum(amount_minor) FROM finance.journal_entries WHERE reference_type='order_refund' AND reference_id=900111)<>263
 OR EXISTS (SELECT FROM finance.postings p JOIN finance.journal_entries e ON e.id=p.entry_id
   WHERE e.reference_type='order_refund' AND e.reference_id=900111 GROUP BY p.entry_id HAVING sum(p.amount_minor)<>0)
 THEN RAISE EXCEPTION 'Multi-line refund postings mismatch'; END IF;
END $$;
