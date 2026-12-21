\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (97201),(97202),(97203),(97204);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('97201000-0000-4000-8000-000000000001',97201),
 ('97202000-0000-4000-8000-000000000001',97202),
 ('97203000-0000-4000-8000-000000000001',97203),
 ('97204000-0000-4000-8000-000000000001',97204);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (97202,97202,'active');
INSERT INTO operators.operators(id,person_id,state) VALUES (97204,97204,'active');
INSERT INTO fulfillment.captains(person_id,active) VALUES (97203,true);
DO $$
DECLARE
 op uuid:='97204000-0000-4000-8000-000000000001';
 merchant uuid:='97202000-0000-4000-8000-000000000001';
 store bigint; city bigint; area bigint; row_data jsonb; i integer;
 case_id bigint; filter_name text; cut bigint; page jsonb; entry jsonb;
 expected jsonb; actual jsonb;
BEGIN
 city:=geography.create_city(op,'YE','مدينة المتابعة');
 area:=geography.create_service_area(op,city,'منطقة المتابعة');
 store:=merchants.create_draft(merchant,'97202000-0000-4000-8000-000000000002','متجر المتابعة');
 PERFORM merchants.save_draft(merchant,store,1,'متجر المتابعة','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,
  handover_method,delivery_service_area_id,delivery_city_name,delivery_service_area_name,delivery_address,recipient_name,delivery_source)
 VALUES
 (9720101,'97201000-0000-4000-8000-000000000011',97201,store,'ready','YER',500,
  'delivery',area,'مدينة المتابعة','منطقة المتابعة','عنوان خاص','مستلم خاص','bthwani'),
 (9720102,'97201000-0000-4000-8000-000000000012',97201,store,'ready','USD',100,
  'delivery',area,'مدينة المتابعة','منطقة المتابعة','عنوان آخر','مستلم آخر','store');

 FOR i IN 1..52 LOOP
  row_data:=support.create_case('97201000-0000-4000-8000-000000000001',9720101,gen_random_uuid(),'Synthetic support','Synthetic message');
  case_id:=(row_data->>'id')::bigint;
  IF i=1 THEN PERFORM support.escalate(op,case_id,gen_random_uuid(),'Synthetic escalation'); END IF;
  IF i=2 THEN PERFORM support.resolve(op,case_id,'Synthetic resolution'); END IF;
 END LOOP;
 PERFORM support.create_case('97201000-0000-4000-8000-000000000001',9720102,gen_random_uuid(),'Other order','Synthetic message');
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 row_data:=support.operator_order_queue(op,NULL,9720101,'all');
 ASSERT jsonb_array_length(row_data->'items')=50 AND (row_data->>'more')::boolean;
 ASSERT NOT EXISTS(SELECT 1 FROM jsonb_array_elements(row_data->'items') x WHERE x->>'orderId'<>'9720101');
 row_data:=support.operator_order_queue(op,((row_data->'items'->49)->>'latestMessageId')::bigint,9720101,'all');
 ASSERT jsonb_array_length(row_data->'items')=2 AND NOT (row_data->>'more')::boolean;
 ASSERT support.operator_order_queue('97201000-0000-4000-8000-000000000001',NULL,9720101,'all')='404'::jsonb;
 ASSERT support.operator_order_queue(op,NULL,0,'all')='400'::jsonb;
 ASSERT support.operator_order_queue(op,NULL,9720101,'invalid')='400'::jsonb;
 ASSERT jsonb_array_length(support.operator_order_queue(op,NULL,9720101,'escalated')->'items')=1;
 FOREACH filter_name IN ARRAY ARRAY['all','open','resolved','escalated'] LOOP
  expected:='[]'; actual:='[]'; cut:=NULL;
  LOOP
   page:=support.operator_queue(op,cut,filter_name);
   FOR entry IN SELECT * FROM jsonb_array_elements(page->'items') LOOP
    IF entry->>'orderId'='9720101' THEN expected:=expected||jsonb_build_array(entry); END IF;
   END LOOP;
   EXIT WHEN NOT (page->>'more')::boolean;
   cut:=((page->'items'->49)->>'latestMessageId')::bigint;
  END LOOP;
  cut:=NULL;
  LOOP
   page:=support.operator_order_queue(op,cut,9720101,filter_name);
   actual:=actual||(page->'items');
   EXIT WHEN NOT (page->>'more')::boolean;
   cut:=((page->'items'->49)->>'latestMessageId')::bigint;
  END LOOP;
  ASSERT expected=actual, 'Filtered queue must match general queue for '||filter_name;
 END LOOP;
END;
$$;
ROLLBACK;
