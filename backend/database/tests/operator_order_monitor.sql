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
 store bigint; city bigint; area bigint; row_data jsonb;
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
 INSERT INTO fulfillment.deliveries(order_id,captain_id,stage,offer_expires_at) VALUES
  (9720101,97203,'assigned',NULL),(9720102,NULL,'offered',clock_timestamp()-interval '1 minute');
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 SELECT to_jsonb(m) INTO row_data FROM commerce.operator_order_monitor m WHERE id=9720101;
 ASSERT row_data->>'captain_id'='97203' AND row_data->>'delivery_stage'='assigned';
 ASSERT NOT (row_data ?| ARRAY['customer_person_id','delivery_address','recipient_name','handoff_code']);
 ASSERT (SELECT delivery_stage FROM commerce.operator_order_monitor WHERE id=9720102)='expired';
 ASSERT (SELECT payment_status FROM commerce.customer_orders WHERE id=9720101)='unpaid';
 ASSERT NOT has_table_privilege('scope_runtime','commerce.orders','INSERT,UPDATE,DELETE');
END;
$$;
ROLLBACK;
