-- Uses the synthetic published offer and Customers from checkout_saleable_verify.
-- The active Operator comes from refund_seed. All changes are rolled back.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
OVERRIDING SYSTEM VALUE VALUES(980211,'00000000-0000-4000-8000-000000980211',902001,902002,'pending','USD',100);
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000902001';
 other uuid:='00000000-0000-4000-8000-000000902003';
 op uuid:='00000000-0000-4000-8000-000000000101';
 key1 uuid:='00000000-0000-4000-8000-000000980212';
 key2 uuid:='00000000-0000-4000-8000-000000980213';
 review_key uuid:='00000000-0000-4000-8000-000000980214';
 prep jsonb; report jsonb; page jsonb; saved jsonb; version text; v_case bigint; n integer; ledger bigint; product jsonb; category jsonb; measured jsonb; merchant uuid; measured_id bigint;
BEGIN
 SELECT count(*) INTO ledger FROM finance.journal_entries;
 IF has_function_privilege('scope_runtime','support.catalogue_reports(bigint,bigint)','EXECUTE')
  OR has_function_privilege('scope_runtime','catalog.offer_report_snapshot(bigint,boolean)','EXECUTE')
  OR has_table_privilege('scope_runtime','catalog.product_report_reviews','INSERT')
 THEN RAISE EXCEPTION 'Private report sources are exposed'; END IF;
 prep:=support.prepare_product_report(customer,902002);
 IF prep#>>'{report,offerId}' IS DISTINCT FROM '902002' OR
  prep#>>'{report,productId}' IS DISTINCT FROM '902003' OR
  prep#>>'{report,variantId}' IS DISTINCT FROM '902004' OR
  prep->>'version' !~ '^[a-f0-9]{64}$' OR
  support.prepare_product_report(customer,999999)<>'404'::jsonb OR
  support.prepare_product_report('00000000-0000-4000-8000-000000000000',902002)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Public preparation failed: %',prep; END IF;
 version:=prep->>'version';
 report:=support.create_product_report(customer,902002,key1,version,'Incorrect unit');
 v_case:=(report->>'id')::bigint;
 IF v_case IS NULL OR report->'orderId'<>'null'::jsonb OR report->'productReport'<>prep->'report'
  OR support.create_product_report(customer,902002,key1,version,'Incorrect unit')<>report
  OR support.product_report_by_request(customer,key1)<>report
  OR support.product_report_by_request(other,key1)<>'404'::jsonb
  OR support.product_report_by_request(customer,key2)<>'404'::jsonb
  OR support.product_report_by_request(customer,'00000000-0000-0000-0000-000000000000')<>'400'::jsonb
  OR support.create_product_report(customer,902002,key1,version,'Changed')<>'409'::jsonb
  OR support.create_case(customer,980211,key1,'بلاغ عن بيانات المنتج','Incorrect unit',NULL)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Report identity or replay failed: %',report; END IF;
 PERFORM support.create_case(customer,980211,key2,'Order case','Order issue',NULL);
 IF support.create_product_report(customer,902002,key2,version,'Order issue')<>'409'::jsonb
  OR support.product_report_by_request(customer,key2)<>'404'::jsonb
  OR support.read_case(other,false,v_case,NULL)<>'404'::jsonb
  OR support.reply(other,false,v_case,key2,'Private')<>'404'::jsonb
  OR support.read_responsibility(op,v_case,NULL)<>'404'::jsonb
  OR support.write_responsibility(op,v_case,key2,0,repeat('a',64),'unresolved','Wrong scope',false)<>'404'::jsonb
  OR catalog.product_report_queue(customer,NULL)<>'403'::jsonb
 THEN RAISE EXCEPTION 'Subject or role isolation failed'; END IF;
 IF EXISTS(SELECT FROM jsonb_array_elements(support.customer_cases(customer,NULL,980211)->'items') c
   WHERE (c->>'id')::bigint=v_case)
  OR NOT EXISTS(SELECT FROM jsonb_array_elements(support.customer_cases(customer,NULL,NULL)->'items') c
   WHERE (c->>'id')::bigint=v_case)
 THEN RAISE EXCEPTION 'Order filtering or shared history failed'; END IF;
 page:=catalog.product_report_queue(op,NULL);
 IF jsonb_array_length(page->'items')<>1 OR page#>>'{items,0,body}'<>'Incorrect unit'
  OR page#>'{items,0,report}'<>prep->'report' OR page#>'{items,0,review}'<>'null'::jsonb
 THEN RAISE EXCEPTION 'Catalogue handoff failed: %',page; END IF;
 version:=page#>>'{items,0,version}';
 -- Catalogue changes invalidate a review of the previous current data.
 UPDATE catalog.products SET title='Updated item',revision=revision+1 WHERE id=902003;
 IF catalog.review_product_report(op,v_case,review_key,version,'confirmed','Incorrect unit')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Stale review was accepted'; END IF;
 IF support.create_product_report(customer,902002,key2,prep->>'version','Stale report')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Stale customer snapshot was accepted'; END IF;
 page:=catalog.product_report_queue(op,NULL);version:=page#>>'{items,0,version}';
 PERFORM support.resolve(op,v_case,'Your report was received');
 saved:=catalog.review_product_report(op,v_case,review_key,version,'confirmed','Verified the label');
 IF saved->>'decision'<>'confirmed' OR saved#>>'{current,title}'<>'Updated item'
  OR catalog.review_product_report(op,v_case,review_key,version,'confirmed','Verified the label')<>saved
  OR catalog.review_product_report(op,v_case,review_key,version,'no_change','Changed')<>'409'::jsonb
  OR catalog.review_product_report(op,v_case,key2,version,'no_change','Competing review')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Review replay or conflict failed: %',saved; END IF;
 BEGIN
  UPDATE catalog.product_report_reviews SET reason='Changed' WHERE case_id=v_case;
  RAISE EXCEPTION 'Review was mutable';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 BEGIN
  UPDATE support.cases SET report_snapshot='{}' WHERE id=v_case;
  RAISE EXCEPTION 'Report reference was mutable';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 UPDATE operators.operators SET state='suspended' WHERE person_id=900101;
 IF catalog.product_report_queue(op,NULL)<>'403'::jsonb OR
  catalog.review_product_report(op,v_case,review_key,version,'confirmed','Verified the label')<>'403'::jsonb
 THEN RAISE EXCEPTION 'Revoked Operator could read or replay'; END IF;
 UPDATE operators.operators SET state='active' WHERE person_id=900101;
 UPDATE catalog.store_items SET available=false WHERE id=902002;
 IF support.prepare_product_report(customer,902002)<>'404'::jsonb OR
  support.product_report_by_request(customer,key1)->>'id'<>report->>'id' OR
  support.create_product_report(customer,902002,key1,prep->>'version','Incorrect unit')->>'id'<>report->>'id' OR
  support.create_product_report(customer,902002,'00000000-0000-4000-8000-000000980215',prep->>'version','New')<>'404'::jsonb
 THEN RAISE EXCEPTION 'Withdrawal and replay failed'; END IF;
 IF catalog.product_report_queue(op,NULL)#>'{items,0,review}'<>saved
  OR support.read_case(customer,false,v_case,NULL)#>>'{case,productReport,title}'<>'Synthetic item'
 THEN RAISE EXCEPTION 'Historical report or review changed'; END IF;
 UPDATE catalog.store_items SET available=true WHERE id=902002;
 FOR n IN 1..51 LOOP
  PERFORM support.create_product_report(customer,902002,('00000000-0000-4000-8000-'||lpad((981000+n)::text,12,'0'))::uuid,
   support.prepare_product_report(customer,902002)->>'version','Report '||n);
 END LOOP;
 page:=catalog.product_report_queue(op,NULL);
 IF jsonb_array_length(page->'items')<>50 OR page->>'more'<>'true' OR
  jsonb_array_length(catalog.product_report_queue(op,(page#>>'{items,49,caseId}')::bigint)->'items')<>2
 THEN RAISE EXCEPTION 'Report pagination failed: %',page; END IF;
 -- Measured offers use a separate public projection and must share the same
 -- report identity and review boundary.
 merchant:='00000000-0000-4000-8000-000000902002';
 INSERT INTO identity.identity_links(provider_subject,person_id) VALUES(merchant,902002);
 INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);
 category:=catalog.manage_product_category(op,'create',0,gen_random_uuid(),NULL,
  '{"nameAr":"تصنيف بلاغ تجريبي","nameEn":"Report test","aliases":[],"active":true,"parentId":null,"sortOrder":10,"icon":"grid"}');
 product:=catalog.create_categorized_public_product(op,gen_random_uuid(),(category->>'id')::bigint,
  'منتج بالقياس','','غرام','{}','04006381333948');
 measured:=catalog.create_variable_sale_offer(merchant,902002,(product->>'variantId')::bigint,
  gen_random_uuid(),'mass',200,'USD',10000,true);
 measured_id:=(measured->>'itemId')::bigint;
 prep:=support.prepare_product_report(customer,measured_id);
 IF prep#>>'{report,offerId}' IS DISTINCT FROM measured_id::text OR
  catalog.public_variable_offer(902002,measured_id) IS NULL OR
  (support.create_product_report(customer,measured_id,gen_random_uuid(),prep->>'version','Wrong measure')->'productReport')
    IS DISTINCT FROM prep->'report'
 THEN RAISE EXCEPTION 'Measured report failed: %',prep; END IF;
 SELECT to_jsonb(p) INTO product FROM catalog.products p WHERE id=902003;
 IF product->>'title'<>'Updated item' OR (SELECT count(*) FROM finance.journal_entries)<>ledger
 THEN RAISE EXCEPTION 'Review changed product or financial data'; END IF;
END;
$test$;
ROLLBACK;
