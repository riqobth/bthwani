-- The isolated checkout fixture provides the Store, Customer, stock and coupon.
BEGIN;
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES('00000000-0000-4000-8000-000000902002',902002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);
DO $test$
DECLARE owner_id uuid:='00000000-0000-4000-8000-000000902002';
 customer uuid:='00000000-0000-4000-8000-000000902001';
 other_id uuid:='00000000-0000-4000-8000-000000902003';
 request_id uuid:='00000000-0000-4000-8000-000000980101';
 v_order bigint; replay bigint; snapshot jsonb; created jsonb; case_id bigint; result jsonb;
BEGIN
 PERFORM content.change_store_page(owner_id,902002,'returns',0,'00000000-0000-4000-8000-000000980102','published','إرجاع أول','');
 PERFORM content.change_store_page(owner_id,902002,'warranty',0,'00000000-0000-4000-8000-000000980103','published','ضمان أول','');
 v_order:=commerce.create_order_with_tender(customer,902002,request_id,ARRAY[902002::bigint],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 IF v_order<=0 THEN RAISE EXCEPTION 'Policy checkout failed: %',v_order; END IF;
 snapshot:=commerce.customer_order_store_policies(customer,v_order);
 IF jsonb_array_length(snapshot)<>2 OR NOT snapshot @> '[{"kind":"warranty","revision":1,"arabic":"ضمان أول"}]'::jsonb OR
  commerce.customer_order_store_policies(other_id,v_order) IS NOT NULL
 THEN RAISE EXCEPTION 'Policy snapshot or access failed: %',snapshot; END IF;
 IF support.create_case(customer,v_order,'00000000-0000-4000-8000-000000980104','ضمان','تفاصيل',902002)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Unfinished order accepted warranty'; END IF;
 PERFORM content.change_store_page(owner_id,902002,'warranty',1,'00000000-0000-4000-8000-000000980105','withdrawn','','');
 PERFORM content.change_store_page(owner_id,902002,'returns',1,'00000000-0000-4000-8000-000000980106','published','إرجاع جديد','');
 replay:=commerce.create_order_with_tender(customer,902002,request_id,ARRAY[902002::bigint],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 IF replay<>v_order OR commerce.customer_order_store_policies(customer,v_order)<>snapshot
 THEN RAISE EXCEPTION 'Replay or historical policy changed'; END IF;
 UPDATE commerce.orders SET status='completed' WHERE id=v_order;
 IF support.create_case(other_id,v_order,'00000000-0000-4000-8000-000000980104','ضمان','تفاصيل',902002)<>'404'::jsonb OR
  support.create_case(customer,v_order,'00000000-0000-4000-8000-000000980104','ضمان','تفاصيل',999999)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Foreign order or item accepted'; END IF;
 created:=support.create_case(customer,v_order,'00000000-0000-4000-8000-000000980104','ضمان','تفاصيل',902002);
 case_id:=(created->>'id')::bigint;
 IF created->>'warrantyItemId'<>'902002' OR created->>'warrantyPolicyRevision'<>'1' OR
  support.create_case(customer,v_order,'00000000-0000-4000-8000-000000980104','ضمان','تفاصيل',902002)<>created OR
  support.create_case(customer,v_order,'00000000-0000-4000-8000-000000980104','ضمان','تفاصيل',NULL)<>'409'::jsonb OR
  support.create_case(customer,v_order,'00000000-0000-4000-8000-000000980104','ضمان','تغيير',902002)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Warranty case association or replay failed: %',created; END IF;
 result:=support.read_case(customer,false,case_id,NULL);
 IF result->'warrantyPolicy'->>'arabic' IS DISTINCT FROM 'ضمان أول' OR support.read_case(other_id,false,case_id,NULL)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Captured warranty detail or access failed: %',result; END IF;
 result:=support.create_case(customer,v_order,'00000000-0000-4000-8000-000000980107','مشكلة أخرى','تفاصيل أخرى',902002);
 IF (result->>'id')::bigint=case_id THEN RAISE EXCEPTION 'Distinct problems were merged'; END IF;
 -- Simulate a pre-capture historical order without attaching current policy.
 DELETE FROM commerce.order_store_policy_snapshots s WHERE s.order_id=v_order;
 IF commerce.customer_order_store_policies(customer,v_order) IS NOT NULL OR
  support.read_case(customer,false,case_id,NULL) ? 'warrantyPolicy'
 THEN RAISE EXCEPTION 'Legacy policy was invented'; END IF;
END;
$test$;
ROLLBACK;

-- A rejected review must roll back the order, stock and coupon together.
BEGIN;
DO $test$
DECLARE result bigint; stock integer; redeemed integer;
BEGIN
 SELECT available_qty INTO stock FROM inventory.stock WHERE id='00000000-0000-4000-8000-000000902006';
 SELECT redeemed_count INTO redeemed FROM promotions.coupons WHERE id=902002;
 BEGIN
  result:=commerce.create_order_with_tender('00000000-0000-4000-8000-000000902001',902002,
   '00000000-0000-4000-8000-000000980108',ARRAY[902002::bigint],ARRAY[1],
   'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
  IF result<=0 THEN RAISE EXCEPTION 'Could not create rollback fixture: %',result; END IF;
  RAISE EXCEPTION USING ERRCODE='P0002',MESSAGE='review mismatch';
 EXCEPTION WHEN no_data_found THEN NULL;
 END;
 IF EXISTS(SELECT FROM commerce.orders WHERE request_id='00000000-0000-4000-8000-000000980108') OR
  (SELECT available_qty FROM inventory.stock WHERE id='00000000-0000-4000-8000-000000902006')<>stock OR
  (SELECT redeemed_count FROM promotions.coupons WHERE id=902002)<>redeemed
 THEN RAISE EXCEPTION 'Rejected review left order, stock or coupon effects'; END IF;
END;
$test$;
ROLLBACK;
