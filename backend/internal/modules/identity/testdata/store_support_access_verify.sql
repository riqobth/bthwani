-- Case-bound Store support access, current authority and immutable reads.
BEGIN;
INSERT INTO identity.people(id) VALUES (917001),(917002),(917003),(917004),(917005);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000917001',917001),
 ('00000000-0000-4000-8000-000000917002',917002),
 ('00000000-0000-4000-8000-000000917003',917003),
 ('00000000-0000-4000-8000-000000917004',917004),
 ('00000000-0000-4000-8000-000000917005',917005);
INSERT INTO operators.operators(id,person_id,state) VALUES (917003,917003,'active'),(917004,917004,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (917001,917001,'active'),(917002,917002,'active');
INSERT INTO merchants.stores(id,name) VALUES (917001,'Synthetic Store A'),(917002,'Synthetic Store B');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (917001,917001),(917002,917002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (917001,917001),(917002,917002);
SET LOCAL session_replication_role=replica;
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 OVERRIDING SYSTEM VALUE VALUES
 (917001,'00000000-0000-4000-8000-000000917101',917005,917001,'pending','USD',100),
 (917002,'00000000-0000-4000-8000-000000917102',917005,917001,'pending','USD',100),
 (917003,'00000000-0000-4000-8000-000000917103',917005,917002,'pending','USD',100);
INSERT INTO finance.order_beneficiaries(order_id,merchant_id)
 SELECT id,CASE WHEN store_id=917001 THEN 917001 ELSE 917002 END FROM commerce.orders WHERE id BETWEEN 917001 AND 917003;
INSERT INTO commerce.order_store_policy_snapshots(order_id,policies)
 SELECT id,jsonb_build_array(jsonb_build_object('kind','warranty','revision',1,'storeId',store_id,'status','published'))
 FROM commerce.orders WHERE id BETWEEN 917001 AND 917003;
INSERT INTO commerce.order_items(order_id,item_id,title,unit,unit_price_minor,quantity,line_total_minor,stock_id,catalog_stock_id)
 SELECT n,1,'Synthetic item','piece',50,2,100,gen_random_uuid(),gen_random_uuid()
 FROM generate_series(917001,917003) n;
INSERT INTO commerce.order_items(order_id,item_id,title,unit,unit_price_minor,quantity,line_total_minor,stock_id,catalog_stock_id)
 VALUES (917001,2,'Measured item','غ',100,1,25,gen_random_uuid(),gen_random_uuid()),
        (917001,3,'Removed item','piece',10,1,10,gen_random_uuid(),gen_random_uuid());
INSERT INTO commerce.order_measured_quantities(order_id,item_id,kind,requested_base,basis_base,rate_minor,currency,offer_revision,amount_minor)
 VALUES (917001,2,'mass',250,1000,100,'USD',1,25);
INSERT INTO commerce.order_item_removal_proposals(id,order_id,expected_revision,merchant_person_id,item_ids,reason,quote)
 VALUES ('00000000-0000-4000-8000-000000917301',917001,1,917001,ARRAY[3]::bigint[],'Unavailable',
  '{"newTotalMinor":100,"subtotalMinor":100,"discountMinor":0}');
INSERT INTO commerce.order_item_removal_decisions(proposal_id,request_id,payer_person_id,accepted,result_revision)
 VALUES ('00000000-0000-4000-8000-000000917301',gen_random_uuid(),917005,true,2);
INSERT INTO support.cases(id,order_id,customer_id,request_id,subject,warranty_item_id,warranty_policy_revision)
 OVERRIDING SYSTEM VALUE SELECT v.*,CASE WHEN v.id IN (917004,917005) THEN NULL ELSE 1 END,CASE WHEN v.id IN (917004,917005) THEN NULL ELSE 1 END FROM (VALUES
 (917001,917001,917005,gen_random_uuid(),'Private case A'),
 (917002,917002,917005,gen_random_uuid(),'Private case B'),
 (917003,917003,917005,gen_random_uuid(),'Private case C'),
 (917004,917001,917004,gen_random_uuid(),'Unrelated private case'),
 (917005,917001,917005,gen_random_uuid(),'Ordinary order case')) AS v(id,order_id,customer_id,request_id,subject);

-- Historical generic Store grants must never authorize the case projection.
INSERT INTO identity.support_temporary_grants(request_id,support_person_id,target_person_id,granted_by_person_id,
 scope_kind,scope_id,reason,expires_at) VALUES
 (gen_random_uuid(),917003,917001,917001,'store',917001,'Historical',clock_timestamp()+interval '1 hour');
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE owner_id uuid:='00000000-0000-4000-8000-000000917001';
 other_id uuid:='00000000-0000-4000-8000-000000917002';
 op_id uuid:='00000000-0000-4000-8000-000000917003';
 other_op uuid:='00000000-0000-4000-8000-000000917004';
 grant_key uuid:=gen_random_uuid(); revoke_key uuid:=gen_random_uuid();
 g jsonb; r jsonb; gid bigint; before_reads bigint; after_reads bigint;
BEGIN
 IF EXISTS (SELECT FROM identity.store_support_requests WHERE subject=other_id)
 THEN RAISE EXCEPTION 'Unauthorized requests must not be recorded'; END IF;
 IF identity.store_support_cases(other_id,917001,NULL,NULL)<>'404'::jsonb OR
  identity.grant_store_support_access(other_id,917001,917001,917003,gen_random_uuid(),300,'Wrong owner')<>'-404'::jsonb
 THEN RAISE EXCEPTION 'Owner scope must be checked'; END IF;
 IF EXISTS (SELECT FROM identity.store_support_requests WHERE subject=other_id)
 THEN RAISE EXCEPTION 'Unauthorized requests must not be recorded'; END IF;
 g:=identity.grant_store_support_access(owner_id,917001,917005,917004,gen_random_uuid(),300,'Order review');
 IF g->>'state'<>'active' OR identity.read_store_support_access(other_op,917005)->>'orderId'<>'917001'
 THEN RAISE EXCEPTION 'Ordinary order case must support scoped access'; END IF;
 r:=identity.read_store_support_access(other_op,917005);
 IF r->'items' IS DISTINCT FROM '[{"id":1,"name":"Synthetic item","quantity":2,"unit":"piece"},{"id":2,"name":"Measured item","quantity":250,"unit":"غ"}]'::jsonb
 THEN RAISE EXCEPTION 'Effective measured order projection failed: %',r; END IF;
 IF identity.grant_store_support_access(owner_id,917001,917004,917003,gen_random_uuid(),300,'Private')<>'404'::jsonb
 THEN RAISE EXCEPTION 'Unrelated private case must be inaccessible'; END IF;
 IF identity.grant_store_support_access(owner_id,917001,917003,917003,gen_random_uuid(),300,'Wrong Store')<>'404'::jsonb
 THEN RAISE EXCEPTION 'Case must belong to Store'; END IF;
 IF identity.read_store_support_access(op_id,917001)<>'403'::jsonb OR
  identity.verify_support_temporary_access(op_id,'store',917001)<>'403'::jsonb OR
  identity.grant_support_temporary_access(op_id,gen_random_uuid(),917003,917001,'store',917001,300,'Generic')<>'403'::jsonb
 THEN RAISE EXCEPTION 'Generic Store access must be fenced'; END IF;
 IF identity.grant_store_support_access(owner_id,917001,917001,917005,gen_random_uuid(),300,'Not operator')<>'404'::jsonb
 THEN RAISE EXCEPTION 'Recipient must be active Operator'; END IF;
 g:=identity.grant_store_support_access(owner_id,917001,917001,917003,grant_key,300,'Case review');
 gid:=(g->>'id')::bigint;
 IF gid IS NULL OR g->>'state'<>'active' OR g->>'ttlSeconds'<>'300' THEN RAISE EXCEPTION 'Grant failed: %',g; END IF;
 IF identity.grant_store_support_access(owner_id,917001,917001,917003,grant_key,300,'Case review')<>g OR
  identity.grant_store_support_access(owner_id,917001,917001,917003,grant_key,301,'Case review')<>'503'::jsonb OR
  identity.grant_store_support_access(owner_id,917001,917001,917003,grant_key,300,'Changed')<>'503'::jsonb OR
  identity.grant_store_support_access(owner_id,917001,917002,917003,grant_key,300,'Case review')<>'503'::jsonb
 THEN RAISE EXCEPTION 'Grant replay must bind all inputs'; END IF;
 IF identity.grant_store_support_access(owner_id,917001,917001,917003,gen_random_uuid(),300,'Duplicate')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Duplicate active case grant'; END IF;
 IF identity.read_store_support_access(op_id,917002)<>'403'::jsonb OR
  identity.read_store_support_access(other_op,917001)<>'403'::jsonb OR
  identity.read_store_support_access(owner_id,917001)<>'403'::jsonb
 THEN RAISE EXCEPTION 'Read must bind actor and case'; END IF;
INSERT INTO support.cases(id,order_id,customer_id,request_id,subject,warranty_item_id,warranty_policy_revision)
  OVERRIDING SYSTEM VALUE SELECT n,917001,917005,gen_random_uuid(),'Page fixture',1,1 FROM generate_series(918000,918100) n;
 IF jsonb_array_length(identity.store_support_cases(owner_id,917001,NULL,NULL)->'requests')<>0
 THEN RAISE EXCEPTION 'Unrequested cases must remain private'; END IF;
 IF identity.request_store_support_access(op_id,917004)<>'404'::jsonb OR
  identity.request_store_support_access(op_id,917003)->>'storeId'<>'917002'
 THEN RAISE EXCEPTION 'Request scope failed'; END IF;
 r:=identity.request_store_support_access(op_id,917001);
 IF r->>'caseId'<>'917001' OR identity.request_store_support_access(op_id,917001)<>r
 THEN RAISE EXCEPTION 'Request replay failed'; END IF;
 INSERT INTO identity.store_support_access_requests(case_id,store_id,support_person_id,store_generation)
  SELECT n,917001,917003,finance.store_ownership_generation(917001) FROM generate_series(918000,918100) n;
 r:=identity.store_support_cases(owner_id,917001,NULL,NULL);
 IF jsonb_array_length(r->'requests')<>100 OR r->>'nextRequestId' IS NULL
 THEN RAISE EXCEPTION 'First request page failed'; END IF;
 r:=identity.store_support_cases(owner_id,917001,(r->>'nextRequestId')::bigint,NULL);
 IF jsonb_array_length(r->'requests') IS DISTINCT FROM 2 OR r->>'nextRequestId' IS NOT NULL
 THEN RAISE EXCEPTION 'Second request page failed: %',r; END IF;
 SELECT count(*) INTO before_reads FROM identity.support_store_access_reads;
 r:=identity.read_store_support_access(op_id,917001);
 SELECT count(*) INTO after_reads FROM identity.support_store_access_reads;
 IF r<>jsonb_build_object('caseId',917001,'orderId',917001,'storeId',917001,'status','pending',
  'items','[{"id":1,"name":"Synthetic item","quantity":2,"unit":"piece"}]'::jsonb,'expiresAt',(SELECT expires_at FROM identity.support_temporary_grants WHERE id=gid)) OR after_reads<>before_reads+1
 THEN RAISE EXCEPTION 'Unexpected projection or audit: %',r; END IF;
 BEGIN
  DELETE FROM identity.support_store_access_reads WHERE grant_id=gid;
  RAISE EXCEPTION 'Read audit must be immutable';
 EXCEPTION WHEN SQLSTATE '55000' THEN NULL;
 END;
 IF identity.revoke_support_temporary_access(op_id,gid,1,gen_random_uuid(),'Generic revoke')<>'403'::jsonb OR
  identity.revoke_store_support_access(other_id,917001,gid,1,gen_random_uuid(),'Wrong owner')<>'-404'::jsonb OR
  identity.revoke_store_support_access(owner_id,917001,gid,2,gen_random_uuid(),'Stale')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Revoke must check authority and revision'; END IF;
 r:=identity.revoke_store_support_access(owner_id,917001,gid,1,revoke_key,'Finished');
 IF r->>'state' IS DISTINCT FROM 'revoked' OR
  identity.revoke_store_support_access(owner_id,917001,gid,1,revoke_key,'Finished')<>r OR
  identity.revoke_store_support_access(owner_id,917001,gid,1,revoke_key,'Changed')<>'503'::jsonb OR
  identity.read_store_support_access(op_id,917001)<>'403'::jsonb
 THEN RAISE EXCEPTION 'Revocation or replay failed'; END IF;
 g:=identity.grant_store_support_access(owner_id,917001,917001,917003,gen_random_uuid(),300,'Second review');
 gid:=(g->>'id')::bigint;
 UPDATE operators.operators SET state='suspended' WHERE person_id=917003;
 IF identity.read_store_support_access(op_id,917001)<>'403'::jsonb THEN RAISE EXCEPTION 'Suspended operator read'; END IF;
 UPDATE operators.operators SET state='active' WHERE person_id=917003;
 UPDATE support.cases SET state='resolved',resolved_by=917003,resolved_at=clock_timestamp() WHERE id=917001;
 IF identity.read_store_support_access(op_id,917001)<>'403'::jsonb THEN RAISE EXCEPTION 'Closed case read'; END IF;
 UPDATE support.cases SET state='open',resolved_by=NULL,resolved_at=NULL WHERE id=917001;
 UPDATE identity.support_temporary_grants SET created_at=clock_timestamp()-interval '10 minutes',
  expires_at=clock_timestamp()-interval '1 minute' WHERE id=gid;
 IF identity.read_store_support_access(op_id,917001)<>'403'::jsonb THEN RAISE EXCEPTION 'Expired grant read'; END IF;
 g:=identity.grant_store_support_access(owner_id,917001,917001,917003,gen_random_uuid(),300,'Before transfer');
 IF g->>'state'<>'active' THEN RAISE EXCEPTION 'Pre-transfer grant failed: %',g; END IF;
 UPDATE merchants.store_owners SET merchant_id=917002 WHERE store_id=917001;
 UPDATE identity.store_access_grants SET revoked_at=clock_timestamp() WHERE person_id=917001 AND store_id=917001;
 INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (917002,917001);
 PERFORM finance.advance_store_ownership_generation(917001);
 IF identity.read_store_support_access(op_id,917001)<>'403'::jsonb OR
  identity.store_support_cases(owner_id,917001,NULL,NULL)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Transferred Store must invalidate old authority'; END IF;
END;
$test$;
ROLLBACK;
