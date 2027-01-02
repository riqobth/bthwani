-- Add physical evidence to the existing mixed settlement fixture.
SET session_replication_role=replica;
INSERT INTO commerce.order_items(order_id,item_id,title,unit,unit_price_minor,quantity,line_total_minor,stock_id,catalog_stock_id)
VALUES (900108,900108,'Synthetic mixed item','unit',100,4,400,
 '00000000-0000-4000-8000-000000000021','00000000-0000-4000-8000-000000000022');
INSERT INTO commerce.order_items(order_id,item_id,title,unit,unit_price_minor,quantity,line_total_minor,stock_id,catalog_stock_id)
VALUES (900106,900106,'Synthetic cash item','unit',100,4,400,
 '00000000-0000-4000-8000-000000000021','00000000-0000-4000-8000-000000000022');
INSERT INTO commerce.after_delivery_reviews(order_id,reason) VALUES (900108,'damaged_item'),(900106,'damaged_item');
INSERT INTO commerce.return_inspections(order_id,item_id,quantity,received_at,received_by,condition,inspected_at,inspected_by)
VALUES (900108,900108,2,'2026-01-01 00:00Z',900101,'apparently_intact','2026-01-02 00:00Z',900101),
       (900106,900106,2,'2026-01-01 00:00Z',900101,'apparently_intact','2026-01-02 00:00Z',900101);
SET session_replication_role=origin;
BEGIN;
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE subject uuid:='00000000-0000-4000-8000-000000000101'; evidence jsonb; version text;
BEGIN
 SELECT value INTO evidence FROM jsonb_array_elements(
   finance.read_return_payment_evidence_page(subject,NULL,NULL,true)->'items')
   WHERE value->>'orderId'='900108' AND value->>'itemId'='900108';
 IF evidence->>'paymentState' IS DISTINCT FROM 'settled'
   OR evidence->>'holdEntryId' IS DISTINCT FROM '9001081'
   OR evidence->>'settlementEntryId' IS DISTINCT FROM '9001083'
   OR evidence->'paymentAllocation' IS DISTINCT FROM
      '{"walletMinor":250,"cashMinor":150,"collectionEntryId":9001082}'::jsonb
 THEN RAISE EXCEPTION 'Mixed return evidence did not verify: %',evidence; END IF;
 SELECT value INTO evidence FROM jsonb_array_elements(
   finance.read_return_payment_evidence_page(subject,NULL,NULL,true)->'items')
   WHERE value->>'orderId'='900106' AND value->>'itemId'='900106';
 IF evidence->>'paymentState' IS DISTINCT FROM 'settled' OR evidence->'holdEntryId' IS DISTINCT FROM 'null'::jsonb
   OR evidence->'paymentAllocation' IS DISTINCT FROM
     '{"walletMinor":0,"cashMinor":400,"collectionEntryId":9001061}'::jsonb
 THEN RAISE EXCEPTION 'Cash return evidence did not verify: %',evidence; END IF;
 SELECT value INTO evidence FROM jsonb_array_elements(
   finance.read_return_payment_evidence_page(subject,NULL,NULL,true)->'items')
   WHERE value->>'orderId'='900108' AND value->>'itemId'='900108';
 SELECT value INTO evidence FROM jsonb_array_elements(
   finance.read_return_payment_evidence_with_coupons(subject,NULL,NULL,true)->'items')
   WHERE value->>'orderId'='900108' AND value->>'itemId'='900108';
 IF evidence->'refundAllocationPreview' IS DISTINCT FROM
   '{"amountMinor":200,"walletMinor":125,"cashMinor":75}'::jsonb
 THEN RAISE EXCEPTION 'Mixed refund allocation preview failed: %',evidence; END IF;
 -- The attestation version belongs to the underlying payment evidence.
 version:=evidence->'attestation'->>'version';
 IF finance.attest_return_coupon_evidence(subject,900108,900108,version,false)->>'state' IS DISTINCT FROM 'recorded'
 THEN RAISE EXCEPTION 'Mixed return attestation failed'; END IF;
END $$;
RESET ROLE;
UPDATE finance.journal_entries SET idempotency_key='synthetic-hidden-settlement' WHERE id=9001063;
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE evidence jsonb;
BEGIN
 SELECT value INTO evidence FROM jsonb_array_elements(finance.read_return_payment_evidence_page(
   '00000000-0000-4000-8000-000000000101',NULL,NULL,true)->'items')
   WHERE value->>'orderId'='900106' AND value->>'itemId'='900106';
 IF evidence->>'paymentState' IS DISTINCT FROM 'collected'
 THEN RAISE EXCEPTION 'Cash collection was not distinguished from settlement: %',evidence; END IF;
END $$;
RESET ROLE;
UPDATE finance.postings SET amount_minor=amount_minor+1 WHERE entry_id=9001082 AND account_id=900105;
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE evidence jsonb;
BEGIN
 SELECT value INTO evidence FROM jsonb_array_elements(finance.read_return_payment_evidence_page(
   '00000000-0000-4000-8000-000000000101',NULL,NULL,true)->'items')
   WHERE value->>'orderId'='900108' AND value->>'itemId'='900108';
 SELECT value INTO evidence FROM jsonb_array_elements(finance.read_return_payment_evidence_with_coupons(
   '00000000-0000-4000-8000-000000000101',NULL,NULL,true)->'items')
   WHERE value->>'orderId'='900108' AND value->>'itemId'='900108';
 IF evidence ? 'refundAllocationPreview' THEN RAISE EXCEPTION 'Corrupt collection produced a preview'; END IF;
 IF evidence->>'paymentState' IS DISTINCT FROM 'evidence_conflict'
 THEN RAISE EXCEPTION 'Corrupt mixed collection was accepted: %',evidence; END IF;
END $$;
ROLLBACK;
