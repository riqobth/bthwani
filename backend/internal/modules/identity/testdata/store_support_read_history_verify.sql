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
 g jsonb; gid bigint; p jsonb; cursor_id bigint;
BEGIN
 g:=identity.grant_store_support_access(owner_id,917001,917001,917003,gen_random_uuid(),300,'Audit test');
 gid:=(g->>'id')::bigint;
 IF gid IS NULL THEN RAISE EXCEPTION 'Grant failed'; END IF;
 IF identity.store_support_read_history(other_id,917001,gid,NULL)<>'404'::jsonb
 OR identity.store_support_read_history(op_id,917001,gid,NULL)<>'404'::jsonb
 OR identity.store_support_read_history(owner_id,917002,gid,NULL)<>'404'::jsonb
 OR identity.store_support_read_history(owner_id,917001,gid,0)<>'400'::jsonb
 THEN RAISE EXCEPTION 'Audit scope validation failed'; END IF;
 FOR n IN 1..101 LOOP
  IF (identity.read_store_support_access(op_id,917001)->>'caseId')<>'917001'
  THEN RAISE EXCEPTION 'Read failed'; END IF;
 END LOOP;
 p:=identity.store_support_read_history(owner_id,917001,gid,NULL);
 cursor_id:=(p->>'nextId')::bigint;
 IF jsonb_array_length(p->'reads')<>100 OR cursor_id IS NULL
 OR (p->'reads'->0->>'supportPersonId')<>'917003' THEN RAISE EXCEPTION 'First page: %',p; END IF;
 p:=identity.store_support_read_history(owner_id,917001,gid,cursor_id);
 IF jsonb_array_length(p->'reads') IS DISTINCT FROM 1 OR p->>'nextId' IS NOT NULL THEN RAISE EXCEPTION 'Second page: %',p; END IF;
 PERFORM identity.revoke_store_support_access(owner_id,917001,gid,1,gen_random_uuid(),'Finished');
 IF jsonb_array_length(identity.store_support_read_history(owner_id,917001,gid,NULL)->'reads')<>100
 THEN RAISE EXCEPTION 'Revocation must preserve audit'; END IF;
 UPDATE merchants.store_owners SET merchant_id=917002 WHERE store_id=917001;
 UPDATE identity.store_access_grants SET revoked_at=clock_timestamp() WHERE person_id=917001 AND store_id=917001;
 INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (917002,917001);
 PERFORM finance.advance_store_ownership_generation(917001);
 IF identity.store_support_read_history(owner_id,917001,gid,NULL)<>'404'::jsonb
 OR identity.store_support_read_history(other_id,917001,gid,NULL)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Transferred audit leaked'; END IF;
END;
$test$;
ROLLBACK;
