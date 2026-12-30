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
 op_id uuid:='00000000-0000-4000-8000-000000917003';
 first_key uuid:=gen_random_uuid(); rejected_key uuid:=gen_random_uuid(); revoke_key uuid:=gen_random_uuid();
 g jsonb; gid bigint;
BEGIN
 g:=identity.grant_store_support_access(owner_id,917001,917001,917003,first_key,300,'First');
 gid:=(g->>'id')::bigint;
 IF gid IS NULL THEN RAISE EXCEPTION 'Initial grant failed: %',g; END IF;
 IF identity.grant_store_support_access(owner_id,917001,917001,917003,rejected_key,300,'Second')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Duplicate must reject'; END IF;
 IF identity.revoke_store_support_access(owner_id,917001,gid,1,revoke_key,'Finished')->>'state' IS DISTINCT FROM 'revoked'
 THEN RAISE EXCEPTION 'Revoke failed'; END IF;
 IF identity.grant_store_support_access(owner_id,917001,917001,917003,rejected_key,300,'Second')<>'409'::jsonb OR
  identity.grant_store_support_access(owner_id,917001,917001,917003,rejected_key,301,'Second')<>'503'::jsonb OR
  identity.grant_store_support_access(op_id,917001,917001,917003,rejected_key,300,'Second')<>'-404'::jsonb
 THEN RAISE EXCEPTION 'Rejected request must remain fenced'; END IF;
 IF identity.grant_store_support_access(owner_id,917001,917001,917003,first_key,300,'First')->>'state' IS DISTINCT FROM 'revoked'
 THEN RAISE EXCEPTION 'Successful replay must not reactivate'; END IF;
 IF identity.revoke_store_support_access(owner_id,917001,gid,1,revoke_key,'Changed')<>'503'::jsonb
 THEN RAISE EXCEPTION 'Revoke payload must be bound'; END IF;
END;
$test$;
ROLLBACK;
