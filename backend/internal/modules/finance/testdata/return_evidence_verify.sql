BEGIN;
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
  subject uuid:='00000000-0000-4000-8000-000000000001';
  page jsonb; plain jsonb; measured jsonb; receipt jsonb; version text; measurement jsonb;
BEGIN
  IF finance.read_return_payment_evidence_page('00000000-0000-4000-8000-000000000099',NULL,NULL,true)
     IS DISTINCT FROM '403'::jsonb THEN RAISE EXCEPTION 'unauthorized read'; END IF;
  IF finance.read_return_payment_evidence_page(subject,900001,NULL,true)
     IS DISTINCT FROM '400'::jsonb THEN RAISE EXCEPTION 'invalid cursor'; END IF;
  IF finance.read_return_payment_evidence_page(subject,999999,999999,true)
     IS DISTINCT FROM '404'::jsonb THEN RAISE EXCEPTION 'unknown cursor'; END IF;
  page:=finance.read_return_payment_evidence_page(subject,NULL,NULL,true);
  SELECT value INTO plain FROM jsonb_array_elements(page->'items') WHERE value->>'orderId'='900001';
  SELECT value INTO measured FROM jsonb_array_elements(page->'items') WHERE value->>'orderId'='900002';
  IF plain->>'returnedQuantity' IS DISTINCT FROM '2' OR plain ? 'measuredQuantity'
     OR measured->'measuredQuantity' IS NULL OR measured->>'returnedQuantity' IS DISTINCT FROM '1'
  THEN RAISE EXCEPTION 'incorrect physical projection: %, %',plain,measured; END IF;
  version:=plain->'attestation'->>'version';
  receipt:=finance.attest_return_coupon_evidence(subject,900001,900001,version,false);
  IF receipt->>'state' IS DISTINCT FROM 'recorded' OR
     finance.attest_return_coupon_evidence(subject,900001,900001,version,false) IS DISTINCT FROM receipt
  THEN RAISE EXCEPTION 'partial return replay failed'; END IF;
  version:=measured->'attestation'->>'version';
  measurement:=measured->'measuredQuantity';
  IF finance.attest_return_measured_evidence(subject,900002,900002,version,'{}'::jsonb)
     IS DISTINCT FROM '409'::jsonb THEN RAISE EXCEPTION 'changed measurement accepted'; END IF;
  receipt:=finance.attest_return_measured_evidence(subject,900002,900002,version,measurement);
  IF receipt->>'state' IS DISTINCT FROM 'recorded' OR
     finance.attest_return_measured_evidence(subject,900002,900002,version,measurement) IS DISTINCT FROM receipt
  THEN RAISE EXCEPTION 'measured return replay failed'; END IF;
END;
$$;
RESET ROLE;
UPDATE operators.operators SET state='suspended' WHERE id=900001;
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
  IF finance.read_return_payment_evidence_page('00000000-0000-4000-8000-000000000001',NULL,NULL,true)
     IS DISTINCT FROM '403'::jsonb THEN RAISE EXCEPTION 'revoked operator read'; END IF;
END;
$$;
ROLLBACK;
