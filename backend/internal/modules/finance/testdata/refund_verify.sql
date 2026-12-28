-- Run as the actual runtime role against the isolated refund database.
SET ROLE scope_runtime;
DO $$
DECLARE
 subject uuid:='00000000-0000-4000-8000-000000000101';
 snapshot jsonb; version text; receipt jsonb; replay jsonb;
BEGIN
 FOR order_id IN 900101..900102 LOOP
   -- Attestation is based on the same public evidence operation used by the UI.
   SELECT value INTO snapshot FROM jsonb_array_elements(
     finance.read_return_payment_evidence_page(subject,NULL,NULL,true)->'items')
     WHERE value->>'orderId'=order_id::text;
   version:=snapshot->'attestation'->>'version';
   IF version IS NULL THEN RAISE EXCEPTION 'missing evidence for %',order_id; END IF;
   receipt:=finance.attest_return_coupon_evidence(subject,order_id,order_id,version,false);
   IF receipt->>'state' IS DISTINCT FROM 'recorded' THEN RAISE EXCEPTION 'attestation failed: %',receipt; END IF;
   IF order_id=900101 THEN
     version:=finance.read_partial_inspected_wallet_refund(subject,order_id,order_id)->>'evidenceVersion';
     IF finance.refund_partial_inspected_wallet_order('00000000-0000-4000-8000-000000000099',
       order_id,order_id,'00000000-0000-4000-8000-000000000201',version,'partial_return_verified')
       IS DISTINCT FROM '403'::jsonb OR finance.refund_partial_inspected_wallet_order(subject,
       order_id,order_id,'00000000-0000-4000-8000-000000000201',repeat('0',64),'partial_return_verified')
       IS DISTINCT FROM '409'::jsonb THEN RAISE EXCEPTION 'unauthorized or stale refund accepted'; END IF;
     receipt:=finance.refund_partial_inspected_wallet_order(subject,order_id,order_id,
       '00000000-0000-4000-8000-000000000201',version,'partial_return_verified');
     replay:=finance.refund_partial_inspected_wallet_order(subject,order_id,order_id,
       '00000000-0000-4000-8000-000000000201',version,'partial_return_verified');
     IF finance.refund_inspected_wallet_order(subject,order_id,order_id,
       '00000000-0000-4000-8000-000000000202',version,'full_return_verified') IS DISTINCT FROM '409'::jsonb
     THEN RAISE EXCEPTION 'cross-mode refund accepted'; END IF;
   ELSE
     version:=finance.read_inspected_wallet_refund(subject,order_id,order_id)->>'evidenceVersion';
     receipt:=finance.refund_inspected_wallet_order(subject,order_id,order_id,
       '00000000-0000-4000-8000-000000000203',version,'full_return_verified');
     replay:=finance.refund_inspected_wallet_order(subject,order_id,order_id,
       '00000000-0000-4000-8000-000000000203',version,'full_return_verified');
   END IF;
   IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' OR receipt IS DISTINCT FROM replay
   THEN RAISE EXCEPTION 'refund or replay failed for %: % / %',order_id,receipt,replay; END IF;
 END LOOP;
END;
$$;
RESET ROLE;
DO $$
BEGIN
 IF (SELECT balance_minor FROM finance.accounts WHERE id=900101)<>600
 OR (SELECT balance_minor FROM finance.accounts WHERE id=900102)<>875
 OR (SELECT balance_minor FROM finance.accounts WHERE id=900104)<>125
 OR (SELECT count(*) FROM finance.journal_entries WHERE reference_type='order_refund' AND reference_id IN (900101,900102))<>2
 OR EXISTS (SELECT FROM finance.postings p JOIN finance.journal_entries e ON e.id=p.entry_id
   WHERE e.reference_type='order_refund' AND e.reference_id IN (900101,900102)
   GROUP BY p.entry_id HAVING sum(p.amount_minor)<>0)
 THEN RAISE EXCEPTION 'refund ledger or balance mismatch'; END IF;
END;
$$;
