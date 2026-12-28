-- Synthetic fixtures in refund_check. All review changes are rolled back.
BEGIN;
DO $$
DECLARE
 op uuid:='00000000-0000-4000-8000-000000000101';
 customer uuid:='00000000-0000-4000-8000-000000000102';
 key1 uuid:='00000000-0000-4000-8000-000000000401';
 key2 uuid:='00000000-0000-4000-8000-000000000402';
 c bigint; other bigint; v text; page jsonb; saved jsonb; q jsonb; i integer; ledger bigint;
BEGIN
 IF has_function_privilege('scope_runtime','commerce.support_review_facts(bigint,bigint)','EXECUTE')
  OR has_function_privilege('scope_runtime','fulfillment.support_review_custody(bigint)','EXECUTE')
  OR has_function_privilege('scope_runtime','finance.support_review_terms(bigint)','EXECUTE')
  OR has_table_privilege('scope_runtime','support.responsibility_reviews','INSERT')
 THEN RAISE EXCEPTION 'Private review sources or table exposed'; END IF;
 SELECT count(*) INTO ledger FROM finance.journal_entries;
 c:=(support.create_case(customer,900101,key1,'Damaged item','Customer report',900101)->>'id')::bigint;
 other:=(support.create_case(customer,900101,key2,'Other issue','Separate issue',NULL)->>'id')::bigint;
 IF c IS NULL OR other IS NULL OR c=other THEN RAISE EXCEPTION 'Case setup failed'; END IF;
 IF support.read_responsibility(customer,c,NULL)<>'403'::jsonb
  OR support.responsibility_queue(customer,NULL)<>'403'::jsonb THEN RAISE EXCEPTION 'Review access leaked'; END IF;
 page:=support.read_responsibility(op,c,NULL); v:=page->>'evidenceVersion';
 IF v !~ '^[a-f0-9]{64}$' OR page->>'itemId'<>'900101'
  OR page#>>'{evidence,commission,source}'<>'preview_agreement'
  OR page#>>'{evidence,commerce,returns,0,condition}'<>'apparently_intact'
  OR page#>'{evidence,fulfillment,stage}' IS DISTINCT FROM 'null'::jsonb
  OR page::text LIKE '%delivery_address%' OR page::text LIKE '%handoff_code%'
 THEN RAISE EXCEPTION 'Evidence projection invalid: %',page; END IF;
 PERFORM set_config('TimeZone','Asia/Riyadh',true);
 IF support.read_responsibility(op,c,NULL)->>'evidenceVersion'<>v THEN RAISE EXCEPTION 'Version depends on timezone'; END IF;
 PERFORM support.resolve(op,c,'Customer resolution');
 saved:=support.write_responsibility(op,c,key1,0,v,'unresolved','Evidence needs review',true);
 IF saved->>'revision'<>'1' OR saved->>'proposal'<>'unresolved' THEN RAISE EXCEPTION 'Review failed: %',saved; END IF;
 IF support.write_responsibility(op,c,key1,0,v,'unresolved','Evidence needs review',true)<>saved
  OR support.write_responsibility(op,c,key1,0,v,'store','Changed',true)<>'409'::jsonb
  OR support.write_responsibility(op,other,key1,0,v,'unresolved','Evidence needs review',true)<>'409'::jsonb
  OR support.write_responsibility(op,c,key2,0,v,'store','Stale revision',false)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Review replay or revision conflict failed'; END IF;
 q:=support.responsibility_queue(op,NULL);
 IF jsonb_array_length(q->'items')<>1 OR q#>>'{items,0,caseId}'<>c::text
  OR (q->'items'->0) ? 'reason' THEN RAISE EXCEPTION 'Finance handoff invalid: %',q; END IF;
 -- A source writer changes physical evidence while holding the order lock.
 PERFORM 1 FROM commerce.orders WHERE id=900101 FOR UPDATE;
 UPDATE commerce.return_inspections SET condition='inconclusive' WHERE order_id=900101 AND item_id=900101;
 IF support.write_responsibility(op,c,key2,1,v,'store','Stale evidence',false)<>'409'::jsonb
  OR support.write_responsibility(op,c,key1,0,v,'unresolved','Evidence needs review',true)<>saved
 THEN RAISE EXCEPTION 'Stale evidence or committed replay failed'; END IF;
 v:=support.read_responsibility(op,c,NULL)->>'evidenceVersion';
 FOR i IN 1..11 LOOP
  saved:=support.write_responsibility(op,c,('00000000-0000-4000-8000-'||lpad((500+i)::text,12,'0'))::uuid,
   i,v,'platform','Synthetic assessment',false);
  IF (saved->>'revision')::integer<>i+1 THEN RAISE EXCEPTION 'Review history failed'; END IF;
 END LOOP;
 page:=support.read_responsibility(op,c,NULL);
 IF jsonb_array_length(page->'items')<>10 OR page->>'more'<>'true' OR page->>'currentRevision'<>'12'
  OR jsonb_array_length(support.read_responsibility(op,c,3)->'items')<>2
  OR jsonb_array_length(support.responsibility_queue(op,NULL)->'items')<>0
 THEN RAISE EXCEPTION 'History or latest referral failed'; END IF;
 IF support.read_responsibility(op,other,NULL)->>'currentRevision'<>'0' THEN RAISE EXCEPTION 'Cases share reviews'; END IF;
 -- Missing historical terms and custody are represented explicitly.
 other:=(support.create_case(customer,900105,'00000000-0000-4000-8000-000000000403','Cancelled order','Order issue',NULL)->>'id')::bigint;
 page:=support.read_responsibility(op,other,NULL);
 IF page#>>'{evidence,commission,source}'<>'missing'
  OR page#>'{evidence,commerce,report}' IS DISTINCT FROM 'null'::jsonb
  OR page#>'{evidence,fulfillment,stage}' IS DISTINCT FROM 'null'::jsonb
 THEN RAISE EXCEPTION 'Missing evidence was inferred'; END IF;
 v:=support.read_responsibility(op,c,NULL)->>'evidenceVersion';
 PERFORM 1 FROM commerce.orders WHERE id=900101 FOR UPDATE;
 INSERT INTO fulfillment.deliveries(order_id,stage) VALUES(900101,'withdrawn');
 IF support.write_responsibility(op,c,'00000000-0000-4000-8000-000000000404',12,v,'captain','Stale custody',false)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Changed custody did not invalidate review'; END IF;

 BEGIN
  UPDATE support.responsibility_reviews SET reason='Changed' WHERE case_id=c;
  RAISE EXCEPTION 'Review mutation allowed';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 UPDATE finance.synthetic_refund_approvers SET enabled=false WHERE person_id=900101;
 IF support.responsibility_queue(op,NULL)<>'403'::jsonb THEN RAISE EXCEPTION 'Revoked Finance access retained'; END IF;
 UPDATE operators.operators SET state='suspended' WHERE person_id=900101;
 IF support.read_responsibility(op,c,NULL)<>'403'::jsonb
  OR support.write_responsibility(op,c,key1,0,v,'unresolved','Evidence needs review',true)<>'403'::jsonb
 THEN RAISE EXCEPTION 'Revoked Support access retained'; END IF;
 IF (SELECT count(*) FROM finance.journal_entries)<>ledger THEN RAISE EXCEPTION 'Review posted money'; END IF;
END $$;
ROLLBACK;
