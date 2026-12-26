\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (89994),(89995),(89996),(89997);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89994000-0000-4000-8000-000000000001',89994),
 ('89995000-0000-4000-8000-000000000001',89995),
 ('89996000-0000-4000-8000-000000000001',89996);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (89994,89994,'active'),(89995,89995,'active');
DO $$
DECLARE owner_id uuid:='89994000-0000-4000-8000-000000000001';
 other_id uuid:='89995000-0000-4000-8000-000000000001';
 target bigint; other_store bigint; item bigint; city bigint:=89994; area bigint:=89994; result jsonb;
BEGIN
 target:=merchants.create_draft(owner_id,'89994000-0000-4000-8000-000000000002','متجر الأولوية');
 other_store:=merchants.create_draft(other_id,'89995000-0000-4000-8000-000000000002','متجر آخر');
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,handover_method) VALUES
  (899940001,gen_random_uuid(),89996,target,'pending','YER',10,'pickup'),
  (899940002,gen_random_uuid(),89996,target,'accepted','YER',10,'pickup'),
  (899940003,gen_random_uuid(),89996,target,'ready','YER',10,'pickup'),
  (899940004,gen_random_uuid(),89996,target,'completed','YER',10,'pickup'),
  (899940005,gen_random_uuid(),89996,other_store,'pending','YER',10,'pickup');
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
  SELECT n,gen_random_uuid(),89996,target,'completed','YER',10 FROM generate_series(899940100,899940130) n;
 INSERT INTO commerce.after_delivery_reviews(order_id,reason) VALUES (899940004,'damaged_item');
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 result:=commerce.store_order_attention(owner_id,target);
 ASSERT result->>'storeId'=target::text;
 ASSERT jsonb_array_length(result->'items')=4 AND result->>'more'='false';
 ASSERT result->'items'='[{"orderId":899940001,"reason":"accept"},{"orderId":899940004,"reason":"report"},{"orderId":899940002,"reason":"prepare"},{"orderId":899940003,"reason":"pickup"}]'::jsonb;
 ASSERT commerce.store_order_attention(other_id,target) IS NULL;
 ASSERT commerce.store_order_attention(owner_id,other_store) IS NULL;
 ASSERT commerce.store_order_attention('89996000-0000-4000-8000-000000000001',target) IS NULL;
 EXECUTE 'RESET ROLE';
 -- Separate Store covers custody, pending inspection, dispatch and waiting-only work.
 INSERT INTO geography.cities(id,country_code,name,created_by) VALUES (city,'YE','مدينة الأولوية',89994);
 INSERT INTO geography.service_areas(id,city_id,name,created_by) VALUES (area,city,'منطقة الأولوية',89994);
 INSERT INTO fulfillment.captains(person_id,active) VALUES (89996,true),(89997,true);
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES (899940006,gen_random_uuid(),89996,other_store,'ready','YER',10),
        (899940008,gen_random_uuid(),89996,other_store,'completed','YER',10);
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,handover_method,
   delivery_service_area_id,delivery_city_name,delivery_service_area_name,delivery_address,recipient_name,delivery_source)
 SELECT n,gen_random_uuid(),89996,other_store,'ready','YER',10,'delivery',area,'مدينة الأولوية','منطقة الأولوية','شارع','مستلم','bthwani'
 FROM unnest(ARRAY[899940007,899940009,899940010,899940011]) n;
 INSERT INTO fulfillment.deliveries(order_id,captain_id,stage,offer_expires_at) VALUES
  (899940006,89996,'assigned',NULL),(899940009,NULL,'offered',clock_timestamp()-interval '1 minute'),
  (899940010,NULL,'offered',clock_timestamp()+interval '1 hour'),(899940011,89997,'authorized',NULL);
 INSERT INTO commerce.after_delivery_reviews(order_id,reason,submitted_at,acknowledged_at,acknowledged_by)
 VALUES (899940008,'damaged_item',clock_timestamp()-interval '1 minute',clock_timestamp(),89995);
 item:=catalog.create_item(other_id,other_store,gen_random_uuid(),'صنف الأولوية','قطعة',10,'YER',1,true);
 INSERT INTO commerce.order_items(order_id,item_id,catalog_stock_id,stock_id,title,unit,unit_price_minor,quantity,line_total_minor)
 SELECT 899940008,i.id,i.stock_id,i.stock_id,'صنف الأولوية','قطعة',10,1,10 FROM catalog.store_items i WHERE i.id=item;
 INSERT INTO commerce.return_inspections(order_id,item_id,quantity,received_by) VALUES (899940008,item,1,89995);
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 result:=commerce.store_order_attention(other_id,other_store);
 ASSERT result->'items'='[{"orderId":899940005,"reason":"accept"},{"orderId":899940006,"reason":"custody"},{"orderId":899940008,"reason":"inspect"},{"orderId":899940007,"reason":"dispatch"},{"orderId":899940009,"reason":"dispatch"}]'::jsonb;
 ASSERT result->>'more'='false';
 EXECUTE 'RESET ROLE';
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
  SELECT n,gen_random_uuid(),89996,target,'pending','YER',10 FROM generate_series(899940200,899940205) n;
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 result:=commerce.store_order_attention(owner_id,target);
 ASSERT jsonb_array_length(result->'items')=5 AND result->>'more'='true';
 ASSERT result->'items'->0->>'orderId'='899940001';
 ASSERT result->'items'->4->>'orderId'='899940203';
 EXECUTE 'RESET ROLE';
 UPDATE identity.store_access_grants SET revoked_at=clock_timestamp() WHERE store_id=target AND person_id=89994;
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 ASSERT commerce.store_order_attention(owner_id,target) IS NULL;
END;
$$;
ROLLBACK;
