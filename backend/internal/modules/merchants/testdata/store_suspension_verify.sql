BEGIN;
DO $test$
DECLARE
 op uuid:='00000000-0000-4000-8000-000000929003';
 owner_subject uuid:='00000000-0000-4000-8000-000000929002';
 customer uuid:='00000000-0000-4000-8000-000000929001';
 request1 uuid:='00000000-0000-4000-8000-000000929101';
 request2 uuid:='00000000-0000-4000-8000-000000929102';
 order_key uuid:='00000000-0000-4000-8000-000000929103';
 first jsonb; r jsonb; old_order bigint; blocked bigint; resumed bigint; rev bigint; changed bigint;
BEGIN
 r:=merchants.operator_store_suspension(op,929002);
 IF r->>'state' IS DISTINCT FROM 'active' OR r->>'revision' IS DISTINCT FROM '0'
 OR r->'reason' IS DISTINCT FROM 'null'::jsonb
 OR merchants.operator_store_suspension(owner_subject,929002)<>'404'::jsonb
 OR merchants.operator_store_suspension(op,929999)<>'404'::jsonb
 OR merchants.set_store_suspension(owner_subject,929002,request1,0,'suspended','Safety review')<>'404'::jsonb
 OR merchants.set_store_suspension(op,929002,request1,0,'suspended',' ')<>'400'::jsonb
 OR merchants.set_store_suspension(op,929002,request1,0,'suspended',chr(160)||'Reason')<>'400'::jsonb
 OR merchants.set_store_suspension(op,929002,request1,0,'suspended','Reason'||chr(65279))<>'400'::jsonb
 OR merchants.set_store_suspension(op,929002,request1,0,'suspended',NULL)<>'400'::jsonb
 OR merchants.set_store_suspension(op,929002,request1,0,'invalid','Reason')<>'400'::jsonb
 THEN RAISE EXCEPTION 'Initial state, authorization or validation failed: %',r; END IF;
 PERFORM commerce.publish_cancellation_policy(op,gen_random_uuid(),0,false,false,false,true);
 old_order:=commerce.create_order_with_tender(customer,929002,order_key,ARRAY[929002::bigint],ARRAY[1],
  'delivery',929002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);
 IF old_order<=0 THEN RAISE EXCEPTION 'Initial checkout failed: %',old_order; END IF;
 first:=merchants.set_store_suspension(op,929002,request1,0,'suspended','Safety review');
 IF first->>'state' IS DISTINCT FROM 'suspended' OR first->>'revision' IS DISTINCT FROM '1'
 OR first->>'reason' IS DISTINCT FROM 'Safety review'
 OR merchants.set_store_suspension(op,929002,request1,0,'suspended','Safety review') IS DISTINCT FROM first
 OR merchants.set_store_suspension(op,929002,request1,0,'suspended','Different')<>'409'::jsonb
 OR merchants.set_store_suspension(op,929002,request2,0,'active','Resolved')<>'409'::jsonb
 OR merchants.set_store_suspension(op,929002,request2,1,'suspended','Still suspended')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Suspension or replay failed: %',first; END IF;
 blocked:=commerce.create_order_with_tender(customer,929002,gen_random_uuid(),ARRAY[929002::bigint],ARRAY[1],
  'delivery',929002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);
 IF blocked<>-6 OR commerce.create_order_with_tender(customer,929002,order_key,ARRAY[929002::bigint],ARRAY[1],
  'delivery',929002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false)<>old_order
 THEN RAISE EXCEPTION 'Suspension gate or historical checkout replay failed: %',blocked; END IF;
 IF NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=929002 AND NOT accepting_orders)
 OR NOT EXISTS(SELECT FROM merchants.discoverable_stores WHERE id=929002 AND NOT accepting_orders)
 OR NOT EXISTS(SELECT FROM merchants.owner_availability WHERE store_id=929002 AND accepting_orders)
 OR NOT EXISTS(SELECT FROM merchants.merchants WHERE id=929002 AND state='active')
 OR catalog.offer_orderable(929002)
 THEN RAISE EXCEPTION 'Effective availability or independent Merchant state failed'; END IF;
 UPDATE merchants.store_availability SET accepting_orders=false,pause_reason='Merchant pause' WHERE store_id=929002;
 IF NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=929002 AND NOT accepting_orders AND pause_reason='')
 OR NOT EXISTS(SELECT FROM merchants.owner_availability WHERE store_id=929002 AND NOT accepting_orders AND pause_reason='Merchant pause')
 OR merchants.next_store_opening(929002,now()) IS NOT NULL
 THEN RAISE EXCEPTION 'Suspension exposed a stale Merchant pause reason'; END IF;
 SELECT revision INTO rev FROM commerce.orders WHERE id=old_order;
 changed:=commerce.transition_store_order(owner_subject,929002,old_order,rev,'reject');
 IF changed<>rev+1
 OR NOT EXISTS(SELECT FROM commerce.orders WHERE id=old_order AND status='rejected')
 THEN RAISE EXCEPTION 'Existing safe order operation blocked'; END IF;
 r:=merchants.set_store_suspension(op,929002,request2,1,'active','Resolved');
 IF r->>'state' IS DISTINCT FROM 'active' OR r->>'revision' IS DISTINCT FROM '2'
 OR merchants.set_store_suspension(op,929002,request1,0,'suspended','Safety review') IS DISTINCT FROM first
 OR NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=929002 AND NOT accepting_orders AND pause_reason='Merchant pause')
 OR NOT EXISTS(SELECT FROM merchants.owner_availability WHERE store_id=929002 AND NOT accepting_orders AND pause_reason='Merchant pause')
 THEN RAISE EXCEPTION 'Reactivation or historical receipt failed: %',r; END IF;
 UPDATE merchants.store_availability SET accepting_orders=true,pause_reason='' WHERE store_id=929002;
 resumed:=commerce.create_order_with_tender(customer,929002,gen_random_uuid(),ARRAY[929002::bigint],ARRAY[1],
  'delivery',929002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);
 IF resumed<=0 THEN RAISE EXCEPTION 'Reactivated checkout failed: %',resumed; END IF;
 BEGIN
  UPDATE merchants.store_suspension_decisions SET reason='changed' WHERE store_id=929002;
  RAISE EXCEPTION 'Decision history was mutable';
 EXCEPTION WHEN check_violation THEN NULL; END;
 BEGIN
  DELETE FROM merchants.store_suspension_decisions WHERE store_id=929002;
  RAISE EXCEPTION 'Decision history was deletable';
 EXCEPTION WHEN check_violation THEN NULL; END;
END $test$;
ROLLBACK;
