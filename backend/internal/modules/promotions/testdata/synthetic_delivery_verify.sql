-- Disposable database only.
BEGIN;
SET session_replication_role=replica;
INSERT INTO identity.people(id) SELECT n FROM generate_series(929001,929003) n;
INSERT INTO identity.identity_links(provider_subject,person_id)
 SELECT ('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,n FROM generate_series(929001,929003) n;
INSERT INTO operators.operators(id,person_id,state) VALUES(929003,929003,'active');
INSERT INTO merchants.stores(id,name) VALUES(929001,'Synthetic Store');
INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at,marketplace_consent)
 VALUES(929001,gen_random_uuid(),'Synthetic Store','City','Address','published',clock_timestamp(),true);
SET session_replication_role=origin;
INSERT INTO promotions.synthetic_delivery_plan_versions
 (plan_key,revision,label,price,deliveries,days,minimum,fee,cost,published)
 VALUES('basic',1,'Basic',1200,4,30,0,400,250,true);
INSERT INTO promotions.synthetic_delivery_plan_stores VALUES('basic',1,929001);
DO $test$
DECLARE customer uuid:='00000000-0000-4000-8000-000000929001';
 other uuid:='00000000-0000-4000-8000-000000929002';
 op uuid:='00000000-0000-4000-8000-000000929003';
 req uuid:=gen_random_uuid(); sub uuid; q jsonb; original jsonb; payload jsonb;
BEGIN
 IF has_table_privilege('scope_runtime','promotions.synthetic_delivery_subscriptions','INSERT') OR
  has_function_privilege('scope_runtime','promotions.synthetic_delivery_receipt(uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'Synthetic subscription authority too broad'; END IF;
 BEGIN
  PERFORM promotions.write_synthetic_delivery(customer,gen_random_uuid(),'plan','{}');
  RAISE EXCEPTION 'Customer edited plan';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 payload:='{"planId":"basic","revision":1,"consent":true}';
 original:=promotions.write_synthetic_delivery(customer,req,'subscribe',payload);
 sub:=(original->>'id')::uuid;
 IF sub IS NULL OR original->'plan'->>'price'<>'1200' OR original->'plan'->>'currency'<>'YER' OR original->'plan' ? 'cost'
 THEN RAISE EXCEPTION 'Invalid receipt %',original; END IF;
 IF promotions.write_synthetic_delivery(customer,req,'subscribe',payload)<>original
 THEN RAISE EXCEPTION 'Replay changed'; END IF;
 BEGIN
  PERFORM promotions.write_synthetic_delivery(other,req,'subscribe',payload);
  RAISE EXCEPTION 'Cross-person replay accepted';
 EXCEPTION WHEN SQLSTATE 'BT014' THEN NULL; END;
 BEGIN
  PERFORM promotions.write_synthetic_delivery(customer,gen_random_uuid(),'subscribe',payload);
  RAISE EXCEPTION 'Duplicate active subscription';
 EXCEPTION WHEN SQLSTATE 'BT014' THEN NULL; END;
 payload:='{"planId":"basic","revision":1,"price":1500,"deliveries":5,"days":30,"minimum":100,"fee":400,"cost":250,"storeIds":["929001"],"published":true}';
 q:=promotions.write_synthetic_delivery(op,gen_random_uuid(),'plan',payload);
 IF q->>'revision'<>'2' OR q->>'price'<>'1500' THEN RAISE EXCEPTION 'Plan update %',q; END IF;
 IF promotions.read_synthetic_delivery_subscription(customer)->'plan'->>'price'<>'1200'
 THEN RAISE EXCEPTION 'Historical terms changed'; END IF;
 BEGIN
  PERFORM promotions.write_synthetic_delivery(op,gen_random_uuid(),'plan',payload);
  RAISE EXCEPTION 'Stale revision accepted';
 EXCEPTION WHEN SQLSTATE 'BT014' THEN NULL; END;
 BEGIN
  PERFORM promotions.write_synthetic_delivery(other,gen_random_uuid(),'cancel',jsonb_build_object('subscriptionId',sub));
  RAISE EXCEPTION 'Other person cancelled subscription';
 EXCEPTION WHEN SQLSTATE 'BT014' THEN NULL; END;
 req:=gen_random_uuid(); payload:=jsonb_build_object('subscriptionId',sub);
 q:=promotions.write_synthetic_delivery(customer,req,'cancel',payload);
 IF q->>'cancelled'<>'true' OR promotions.write_synthetic_delivery(customer,req,'cancel',payload)<>q
 THEN RAISE EXCEPTION 'Cancellation replay failed'; END IF;
 IF promotions.read_synthetic_delivery_subscription(customer)->>'cancelled'<>'true'
 THEN RAISE EXCEPTION 'Cancellation ended paid period'; END IF;
 BEGIN
  DELETE FROM promotions.synthetic_delivery_plan_versions WHERE plan_key='basic';
  RAISE EXCEPTION 'Evidence deleted';
 EXCEPTION WHEN object_not_in_prerequisite_state THEN NULL; END;
END $test$;
ROLLBACK;
