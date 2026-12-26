\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (19828001),(19828002),(19828003);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('19828001-0000-4000-8000-000000000001',19828001),
 ('19828002-0000-4000-8000-000000000001',19828002),
 ('19828003-0000-4000-8000-000000000001',19828003);
INSERT INTO operators.operators(id,person_id,state) VALUES (19828001,19828001,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (19828002,19828002,'active');
DO $$
DECLARE fixture_category bigint; category_product jsonb;
 op uuid:='19828001-0000-4000-8000-000000000001';
 merchant uuid:='19828002-0000-4000-8000-000000000001';
 customer uuid:='19828003-0000-4000-8000-000000000001';
 store bigint; city bigint; area bigint; variant bigint; item bigint;
 first_order bigint; second_order bigint; pending_order bigint; rev bigint;
 result jsonb; report jsonb;
 central jsonb:=jsonb_build_object('name','Measured performance','city','Aden','address','Street');
BEGIN
 fixture_category:=(catalog.manage_product_category(op,'create',0,gen_random_uuid(),NULL,jsonb_build_object('nameAr','اختبار التصنيف '||gen_random_uuid()::text,'nameEn','','aliases','[]'::jsonb,
  'active',true,'parentId',NULL,'sortOrder',0,'icon','grid'))->>'id')::bigint;
 ASSERT fixture_category>0;
 city:=geography.create_city(op,'YE','Measured performance city');
 area:=geography.create_service_area(op,city,'Measured performance area');
 store:=merchants.create_draft(merchant,gen_random_uuid(),'Measured performance');
 ASSERT merchants.save_categorized_draft(merchant,store,1,'Measured performance','Aden','Street',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='البقالات والسوبر ماركت'),'submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 ASSERT merchants.set_store_availability(merchant,store,1,true,'',true,true,next_service_area_ids=>ARRAY[area]::bigint[])=2;
 category_product:=catalog.save_shared_product(op,0,0,'Reporting rice','Brand','Bulk','{}','');
 PERFORM catalog.assign_product_category(op,(category_product->>'productId')::bigint,1,fixture_category);
 result:=category_product;
 variant:=(result->>'variantId')::bigint;
 result:=catalog.create_variable_sale_offer(merchant,store,variant,gen_random_uuid(),'mass',2500,'YER',2000,true);
 item:=(result->>'itemId')::bigint;
 ASSERT item>0;

 rev:=(catalog.owner_variable_offer(merchant,store,item)->>'revision')::bigint;
 first_order:=commerce.create_measured_pickup_order(customer,store,gen_random_uuid(),item,'mass',400,rev,2500,'YER',NULL,NULL,central);
 ASSERT first_order>0, 'first measured order: '||first_order;
 rev:=(catalog.owner_variable_offer(merchant,store,item)->>'revision')::bigint;
 second_order:=commerce.create_measured_pickup_order(customer,store,gen_random_uuid(),item,'mass',800,rev,2500,'YER',NULL,NULL,central);
 ASSERT second_order>0, 'second measured order: '||second_order;
 rev:=(catalog.owner_variable_offer(merchant,store,item)->>'revision')::bigint;
 pending_order:=commerce.create_measured_pickup_order(customer,store,gen_random_uuid(),item,'mass',200,rev,2500,'YER',NULL,NULL,central);
 ASSERT pending_order>0, 'pending measured order: '||pending_order;
 UPDATE commerce.orders SET status='completed',created_at=statement_timestamp()-interval '1 hour'
 WHERE id IN (first_order,second_order);
 UPDATE commerce.orders SET created_at=statement_timestamp()-interval '1 hour' WHERE id=pending_order;

 EXECUTE 'SET LOCAL ROLE scope_runtime';
 report:=commerce.store_performance(merchant,store,7);
 ASSERT report->'topItems'=jsonb_build_array(jsonb_build_object(
   'itemId',item,'title','Reporting rice · Bulk','unit','غ','measurementKind','mass','quantity',1200,'orderCount',2
  )), 'measured performance: '||coalesce(report::text,'null');
 ASSERT report->'completedSales'=jsonb_build_array(jsonb_build_object('currency','YER','orderCount',2,'totalMinor',3000));
 ASSERT commerce.store_performance(customer,store,7) IS NULL;
END;
$$;
ROLLBACK;
