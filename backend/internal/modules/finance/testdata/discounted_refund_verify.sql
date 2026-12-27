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
