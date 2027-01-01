-- Disposable database only.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES(934001),(934002),(934003);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000934001',934001),
 ('00000000-0000-4000-8000-000000934002',934002),
 ('00000000-0000-4000-8000-000000934003',934003);
INSERT INTO operators.operators(id,person_id,state) VALUES
 (934002,934002,'active'),(934003,934003,'active');
INSERT INTO merchants.stores(id,name) VALUES(934001,'Policy Store A'),(934002,'Policy Store B');
INSERT INTO finance.store_commission_publishers(person_id,store_id,enabled) VALUES(934002,934001,true);
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000934001';
 publisher uuid:='00000000-0000-4000-8000-000000934002';
 other_op uuid:='00000000-0000-4000-8000-000000934003';
 parcel_request uuid:=gen_random_uuid(); commission_request uuid:=gen_random_uuid();
 parcel jsonb; commission jsonb; later jsonb; rows jsonb;
BEGIN
 IF has_function_privilege('scope_runtime','logistics.parcel_policy_actor(uuid,boolean)','EXECUTE')
    OR has_table_privilege('scope_runtime','logistics.parcel_policy_versions','INSERT')
    OR has_table_privilege('scope_runtime','finance.store_commissions','INSERT')
 THEN RAISE EXCEPTION 'Policy authority too broad'; END IF;
 BEGIN
  PERFORM logistics.publish_parcel_policy(customer,gen_random_uuid(),0,ARRAY['documents'],ARRAY['small'],1000,true,ARRAY['other']);
  RAISE EXCEPTION 'Customer published parcel policy';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 parcel:=logistics.publish_parcel_policy(publisher,parcel_request,0,ARRAY['documents'],ARRAY['small'],1000,false,ARRAY['other']);
 IF logistics.get_parcel_policy(publisher,true)<>parcel
    OR parcel->>'allowFragile'<>'false'
    OR logistics.publish_parcel_policy(publisher,parcel_request,0,ARRAY['documents'],ARRAY['small'],1000,false,ARRAY['other'])<>parcel
 THEN RAISE EXCEPTION 'Parcel readback or replay failed'; END IF;
 INSERT INTO logistics.parcel_requests
  (id,customer_person_id,pickup_area_id,pickup_address,dropoff_area_id,dropoff_address,
   recipient_name,parcel_description,item_type,size_class,weight_grams)
  OVERRIDING SYSTEM VALUE VALUES
  (934010,934001,934001,'Pickup',934001,'Dropoff','Recipient','Documents','documents','small',900);
 BEGIN
  INSERT INTO logistics.parcel_requests
   (id,customer_person_id,pickup_area_id,pickup_address,dropoff_area_id,dropoff_address,
    recipient_name,parcel_description,item_type,size_class,weight_grams,fragile)
   OVERRIDING SYSTEM VALUE VALUES
   (934011,934001,934001,'Pickup',934001,'Dropoff','Recipient','Glass','other','small',900,true);
  RAISE EXCEPTION 'Fragile parcel accepted by denying policy';
 EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
 IF EXISTS(SELECT FROM logistics.parcel_requests WHERE id=934011)
 THEN RAISE EXCEPTION 'Rejected fragile parcel was stored'; END IF;
 BEGIN
  PERFORM logistics.get_parcel_policy(customer,true);
  RAISE EXCEPTION 'Customer read operator policy';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM logistics.publish_parcel_policy(publisher,parcel_request,0,ARRAY['documents'],ARRAY['small'],2000,true,ARRAY['other']);
  RAISE EXCEPTION 'Changed parcel replay accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN
  PERFORM logistics.publish_parcel_policy(publisher,gen_random_uuid(),0,ARRAY['documents'],ARRAY['small'],2000,true,ARRAY['other']);
  RAISE EXCEPTION 'Stale parcel revision accepted';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 later:=logistics.publish_parcel_policy(publisher,gen_random_uuid(),(parcel->>'version')::bigint,
   ARRAY['documents','other'],ARRAY['small'],2000,true,ARRAY['damaged']);
 IF later->>'version'=parcel->>'version' OR later->>'allowFragile'<>'true'
    OR logistics.publish_parcel_policy(publisher,parcel_request,0,ARRAY['documents'],ARRAY['small'],1000,false,ARRAY['other'])<>parcel
 THEN RAISE EXCEPTION 'Parcel history changed'; END IF;
 INSERT INTO logistics.parcel_requests
  (id,customer_person_id,pickup_area_id,pickup_address,dropoff_area_id,dropoff_address,
   recipient_name,parcel_description,item_type,size_class,weight_grams,fragile)
  OVERRIDING SYSTEM VALUE VALUES
  (934012,934001,934001,'Pickup',934001,'Dropoff','Recipient','Glass','other','small',900,true);
 IF NOT EXISTS(SELECT FROM logistics.parcel_requests WHERE id=934012 AND fragile AND parcel_policy_version=(later->>'version')::bigint)
 THEN RAISE EXCEPTION 'Fragile parcel was not committed to the allowing policy'; END IF;
 BEGIN
  UPDATE logistics.parcel_requests SET fragile=false WHERE id=934012;
  RAISE EXCEPTION 'Committed fragile state was mutable';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 IF NOT EXISTS(SELECT FROM logistics.parcel_requests WHERE id=934012 AND fragile)
 THEN RAISE EXCEPTION 'Committed fragile state changed'; END IF;
 IF NOT EXISTS(SELECT FROM logistics.parcel_requests WHERE id=934010 AND parcel_policy_version=(parcel->>'version')::bigint)
 THEN RAISE EXCEPTION 'Parcel commitment changed'; END IF;
 INSERT INTO logistics.parcel_requests
  (id,customer_person_id,pickup_area_id,pickup_address,dropoff_area_id,dropoff_address,
   recipient_name,parcel_description)
  OVERRIDING SYSTEM VALUE VALUES
  (934013,934001,934001,'Pickup',934001,'Dropoff','Recipient','Quick request');
 IF EXISTS(SELECT FROM logistics.parcel_requests WHERE id=934013 AND parcel_policy_version IS NOT NULL)
 THEN RAISE EXCEPTION 'Unclassified request captured policy too early'; END IF;
 BEGIN
  UPDATE logistics.parcel_requests SET item_type='documents',size_class='small',weight_grams=900,
   fragile=true,parcel_policy_version=(parcel->>'version')::bigint WHERE id=934013;
  RAISE EXCEPTION 'Operator classification bypassed fragile policy';
 EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
 UPDATE logistics.parcel_requests SET item_type='documents',size_class='small',weight_grams=900,
  fragile=false,parcel_policy_version=(parcel->>'version')::bigint WHERE id=934013;
 IF NOT EXISTS(SELECT FROM logistics.parcel_requests WHERE id=934013
   AND item_type='documents' AND parcel_policy_version=(parcel->>'version')::bigint)
 THEN RAISE EXCEPTION 'Operator classification did not capture current policy'; END IF;
 BEGIN
  UPDATE logistics.parcel_requests SET fragile=true WHERE id=934013;
  RAISE EXCEPTION 'Operator-classified cargo state was mutable';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 -- The original return permission remains applicable after a new policy is published.
 UPDATE logistics.parcel_requests SET status='returned',exception_reason='other',
  exception_count=1,exception_at=clock_timestamp() WHERE id=934010;
 BEGIN
  UPDATE logistics.parcel_policy_versions SET max_weight_grams=3000 WHERE version=(parcel->>'version')::bigint;
  RAISE EXCEPTION 'Parcel history mutable';
 EXCEPTION WHEN object_not_in_prerequisite_state THEN NULL; END;
 IF finance.list_operator_store_commission_policies(customer)<>'403'::jsonb
    OR finance.set_store_commission_policy(other_op,934001,700,0,gen_random_uuid())<>'403'::jsonb
    OR finance.set_store_commission_policy(publisher,934002,700,0,gen_random_uuid())<>'403'::jsonb
 THEN RAISE EXCEPTION 'Commission scope bypassed'; END IF;
 rows:=finance.list_operator_store_commission_policies(publisher);
 IF NOT EXISTS(SELECT FROM jsonb_array_elements(rows) v WHERE v->>'storeId'='934001' AND v->>'canManage'='true')
    OR NOT EXISTS(SELECT FROM jsonb_array_elements(rows) v WHERE v->>'storeId'='934002' AND v->>'canManage'='false')
 THEN RAISE EXCEPTION 'Commission scope readback failed'; END IF;
 commission:=finance.set_store_commission_policy(publisher,934001,700,0,commission_request);
 IF commission->>'revision'<>'1' OR commission->>'commissionBps'<>'700'
    OR finance.set_store_commission_policy(publisher,934001,700,0,commission_request)<>commission
    OR finance.set_store_commission_policy(publisher,934001,800,0,commission_request)<>'409'::jsonb
    OR finance.set_store_commission_policy(publisher,934001,800,0,gen_random_uuid())<>'409'::jsonb
 THEN RAISE EXCEPTION 'Commission revision or replay failed'; END IF;
 UPDATE finance.store_commission_publishers SET enabled=false WHERE person_id=934002 AND store_id=934001;
 IF finance.set_store_commission_policy(publisher,934001,700,0,commission_request)<>'403'::jsonb
 THEN RAISE EXCEPTION 'Revoked publisher replayed'; END IF;
END $test$;
ROLLBACK;
