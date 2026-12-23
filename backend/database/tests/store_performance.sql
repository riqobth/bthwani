\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (89981),(89982),(89983);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89981000-0000-4000-8000-000000000001',89981),
 ('89982000-0000-4000-8000-000000000001',89982),
 ('89983000-0000-4000-8000-000000000001',89983);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (89981,89981,'active'),(89982,89982,'active');
DO $$
DECLARE
 owner_id uuid:='89981000-0000-4000-8000-000000000001';
 other_id uuid:='89982000-0000-4000-8000-000000000001';
 customer_id uuid:='89983000-0000-4000-8000-000000000001';
 target bigint;
 other_store bigint;
 empty_store bigint;
 boundary_store bigint;
 item_a bigint;
 item_b bigint;
 other_item bigint;
 stock_a uuid;
 stock_b uuid;
 catalog_a uuid;
 catalog_b uuid;
 stock_other uuid;
 catalog_other uuid;
 perf jsonb;
 perf30 jsonb;
 empty_perf jsonb;
 boundary_perf jsonb;
 activity jsonb;
BEGIN
 target:=merchants.create_draft(owner_id,'89981000-0000-4000-8000-000000000002','متجر الأداء');
 other_store:=merchants.create_draft(other_id,'89982000-0000-4000-8000-000000000002','متجر آخر');
 empty_store:=merchants.create_draft(owner_id,'89981000-0000-4000-8000-000000000003','متجر فارغ');
 boundary_store:=merchants.create_draft(owner_id,'89981000-0000-4000-8000-000000000006','متجر الحدود');
 item_a:=catalog.create_item(owner_id,target,'89981000-0000-4000-8000-000000000004','خبز','رغيف',100,'YER',1000,true);
 item_b:=catalog.create_item(owner_id,target,'89981000-0000-4000-8000-000000000005','ماء','زجاجة',50,'YER',1000,true);
 other_item:=catalog.create_item(other_id,other_store,'89982000-0000-4000-8000-000000000003','صنف آخر','قطعة',9999,'YER',10,true);
 ASSERT item_a > 0 AND item_b > 0 AND other_item > 0;
 SELECT i.stock_id,s.catalog_stock_id INTO stock_a,catalog_a FROM catalog.store_items i JOIN inventory.stock s ON s.id=i.stock_id WHERE i.id=item_a;
 SELECT i.stock_id,s.catalog_stock_id INTO stock_b,catalog_b FROM catalog.store_items i JOIN inventory.stock s ON s.id=i.stock_id WHERE i.id=item_b;
 SELECT i.stock_id,s.catalog_stock_id INTO stock_other,catalog_other FROM catalog.store_items i JOIN inventory.stock s ON s.id=i.stock_id WHERE i.id=other_item;
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,created_at) VALUES
 (899810001,'89981000-0000-4000-8000-000000000011',89983,target,'completed','YER',250,statement_timestamp()-interval '1 day'),
 (899810002,'89981000-0000-4000-8000-000000000012',89983,target,'completed','YER',100,statement_timestamp()-interval '2 days'),
 (899810003,'89981000-0000-4000-8000-000000000013',89983,target,'completed','USD',500,statement_timestamp()-interval '3 days'),
 (899810004,'89981000-0000-4000-8000-000000000014',89983,target,'pending','YER',10000,statement_timestamp()-interval '4 days'),
 (899810005,'89981000-0000-4000-8000-000000000015',89983,target,'cancelled','YER',5000,statement_timestamp()-interval '5 days'),
 (899810006,'89981000-0000-4000-8000-000000000016',89983,target,'completed','YER',900,statement_timestamp()-interval '8 days'),
 (899810007,'89981000-0000-4000-8000-000000000017',89983,target,'completed','YER',50,statement_timestamp()-interval '29 days'),
 (899810008,'89981000-0000-4000-8000-000000000018',89983,target,'completed','YER',750,statement_timestamp()-interval '30 days 1 hour'),
 (899810009,'89981000-0000-4000-8000-000000000019',89983,other_store,'completed','YER',9999,statement_timestamp()-interval '1 day'),
 (899810010,'89981000-0000-4000-8000-000000000020',89983,target,'accepted','YER',120,statement_timestamp()-interval '1 day'),
 (899810011,'89981000-0000-4000-8000-000000000021',89983,target,'ready','YER',130,statement_timestamp()-interval '2 days'),
 (899810012,'89981000-0000-4000-8000-000000000022',89983,target,'rejected','YER',140,statement_timestamp()-interval '3 days'),
 (899810020,'89981000-0000-4000-8000-000000000031',89983,boundary_store,'pending','YER',10,statement_timestamp()-interval '7 days'),
 (899810021,'89981000-0000-4000-8000-000000000032',89983,boundary_store,'accepted','YER',10,statement_timestamp());
 INSERT INTO commerce.order_items(order_id,item_id,catalog_stock_id,stock_id,title,unit,unit_price_minor,quantity,line_total_minor) VALUES
 (899810001,item_a,catalog_a,stock_a,'خبز','رغيف',100,2,200),
 (899810001,item_b,catalog_b,stock_b,'ماء','زجاجة',50,1,50),
 (899810002,item_a,catalog_a,stock_a,'خبز','رغيف',100,1,100),
 (899810003,item_b,catalog_b,stock_b,'ماء','زجاجة',50,10,500),
 (899810004,item_a,catalog_a,stock_a,'خبز','رغيف',100,100,10000),
 (899810005,item_a,catalog_a,stock_a,'خبز','رغيف',100,50,5000),
 (899810006,item_a,catalog_a,stock_a,'خبز','رغيف',100,9,900),
 (899810007,item_b,catalog_b,stock_b,'ماء','زجاجة',50,1,50),
 (899810008,item_b,catalog_b,stock_b,'ماء','زجاجة',50,15,750),
 (899810009,other_item,catalog_other,stock_other,'صنف آخر','قطعة',9999,1,9999);

 EXECUTE 'SET LOCAL ROLE scope_runtime';
 perf:=commerce.store_performance(owner_id,target,7);
 ASSERT perf->>'storeId'=target::text AND perf->>'days'='7';
 ASSERT (perf->>'until')::timestamptz-(perf->>'from')::timestamptz=interval '7 days';
 ASSERT (perf->'counts')='{"pending":1,"accepted":1,"ready":1,"completed":3,"cancelled":1,"rejected":1}'::jsonb;
 ASSERT (perf->'completedSales')='[{"currency":"USD","orderCount":1,"totalMinor":500},{"currency":"YER","orderCount":2,"totalMinor":350}]'::jsonb;
 ASSERT (perf->'topItems')=jsonb_build_array(
  jsonb_build_object('itemId',item_a,'title','خبز','unit','رغيف','quantity',3,'orderCount',2),
  jsonb_build_object('itemId',item_b,'title','ماء','unit','زجاجة','quantity',11,'orderCount',2));

 perf30:=commerce.store_performance(owner_id,target,30);
 ASSERT perf30->>'days'='30';
 ASSERT (perf30->>'until')::timestamptz-(perf30->>'from')::timestamptz=interval '30 days';
 ASSERT (perf30->'counts')='{"pending":1,"accepted":1,"ready":1,"completed":5,"cancelled":1,"rejected":1}'::jsonb;
 ASSERT (perf30->'completedSales')='[{"currency":"USD","orderCount":1,"totalMinor":500},{"currency":"YER","orderCount":4,"totalMinor":1300}]'::jsonb;
 ASSERT (perf30->'topItems')=jsonb_build_array(
  jsonb_build_object('itemId',item_a,'title','خبز','unit','رغيف','quantity',12,'orderCount',3),
  jsonb_build_object('itemId',item_b,'title','ماء','unit','زجاجة','quantity',12,'orderCount',3));

 empty_perf:=commerce.store_performance(owner_id,empty_store,7);
 ASSERT empty_perf->>'storeId'=empty_store::text;
 ASSERT (empty_perf->'counts')='{"pending":0,"accepted":0,"ready":0,"completed":0,"cancelled":0,"rejected":0}'::jsonb;
 ASSERT (empty_perf->'completedSales')='[]'::jsonb AND (empty_perf->'topItems')='[]'::jsonb;

 boundary_perf:=commerce.store_performance(owner_id,boundary_store,7);
 ASSERT (boundary_perf->'counts')='{"pending":1,"accepted":0,"ready":0,"completed":0,"cancelled":0,"rejected":0}'::jsonb;

 ASSERT commerce.store_performance(other_id,target,7) IS NULL;
 ASSERT commerce.store_performance(owner_id,other_store,7) IS NULL;
 ASSERT commerce.store_performance(customer_id,target,7) IS NULL;

 activity:=commerce.store_order_activity(owner_id,target);
 ASSERT (SELECT count(*) FROM jsonb_object_keys(activity))=4;
 ASSERT activity=jsonb_build_object('storeId',perf->'storeId','from',perf->'from','until',perf->'until','counts',perf->'counts');
 ASSERT (activity->>'until')::timestamptz-(activity->>'from')::timestamptz=interval '7 days';

 BEGIN
  PERFORM commerce.store_performance(owner_id,target,31);
  ASSERT false;
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 BEGIN
  PERFORM commerce.store_performance(owner_id,target,0);
  ASSERT false;
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 BEGIN
  PERFORM commerce.store_performance(owner_id,target,NULL);
  ASSERT false;
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;

 EXECUTE 'RESET ROLE';
 UPDATE identity.store_access_grants SET revoked_at=statement_timestamp() WHERE person_id=89981 AND store_id=target;
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 ASSERT commerce.store_performance(owner_id,target,7) IS NULL;
 ASSERT commerce.store_order_activity(owner_id,target) IS NULL;
END;
$$;
ROLLBACK;
