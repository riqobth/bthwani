\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (932901),(932902),(932903);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('93290100-0000-4000-8000-000000000001',932901),
 ('93290200-0000-4000-8000-000000000002',932902),
 ('93290300-0000-4000-8000-000000000003',932903);
INSERT INTO operators.operators(id,person_id,state) VALUES (932901,932901,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (932902,932902,'active'),(932903,932903,'active');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE fixture_category bigint; category_product jsonb; op uuid:='93290100-0000-4000-8000-000000000001';
 m uuid:='93290200-0000-4000-8000-000000000002'; other uuid:='93290300-0000-4000-8000-000000000003';
 store bigint; city bigint; area bigint; item bigint; stock uuid; supplier uuid; epoch bigint;
 branch uuid:=gen_random_uuid(); request uuid:=gen_random_uuid(); receipt_id uuid:=gen_random_uuid();
 direct_id uuid:=gen_random_uuid(); central_id uuid:=gen_random_uuid(); cancel_id uuid:=gen_random_uuid(); reject_id uuid:=gen_random_uuid();
 order_id uuid; another uuid; j jsonb; purchase jsonb; received jsonb; rejection jsonb; cancellation jsonb;
 expiry date:=timezone('Asia/Aden',clock_timestamp())::date+30;
BEGIN
 fixture_category:=(catalog.manage_product_category(op,'create',0,gen_random_uuid(),NULL,jsonb_build_object('nameAr','اختبار التصنيف '||gen_random_uuid()::text,'nameEn','','aliases','[]'::jsonb,
  'active',true,'parentId',NULL,'sortOrder',0,'icon','grid'))->>'id')::bigint;
 ASSERT fixture_category>0;
 city:=geography.create_city(op,'YE','Procurement city');
 area:=geography.create_service_area(op,city,'Procurement area');
 store:=merchants.create_draft(m,gen_random_uuid(),'Procurement store');
 PERFORM merchants.save_categorized_draft(m,store,1,'Procurement store','Aden','Street',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='البقالات والسوبر ماركت'),'submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 category_product:=catalog.save_shared_product(op,0,0,'Bulk rice','','Bulk','{}','');
 PERFORM catalog.assign_product_category(op,(category_product->>'productId')::bigint,1,fixture_category);
 j:=category_product;
 j:=catalog.create_variable_sale_offer(m,store,(j->>'variantId')::bigint,gen_random_uuid(),'mass',100,'YER',2000,true);
 item:=(j->>'itemId')::bigint;
 j:=inventory.replenishment_evidence(m,store,item);
 stock:=(j->>'stockId')::uuid; epoch:=(j->>'unitEpoch')::bigint;
 supplier:=(inventory.create_supplier(m,store,gen_random_uuid(),'Supplier')->>'id')::uuid;
 PERFORM set_config('test.measured_procurement.store',store::text,true);
 PERFORM set_config('test.measured_procurement.item',item::text,true);
 PERFORM set_config('test.measured_procurement.stock',stock::text,true);
 PERFORM set_config('test.measured_procurement.request',request::text,true);
 PERFORM merchants.save_store_branch(m,store,branch,0,'Branch','Street',area,true);
 ASSERT inventory.create_measured_purchase(other,store,item,'mass',request,supplier,'Supplier',1000,stock,epoch)='404'::jsonb;
 ASSERT inventory.create_measured_purchase(m,store,item,'volume',request,supplier,'Supplier',1000,stock,epoch)='404'::jsonb;
 ASSERT inventory.create_measured_purchase(m,store,item,'mass',request,supplier,'Supplier',1000,stock,epoch+1)='409'::jsonb;
 purchase:=inventory.create_measured_purchase(m,store,item,'mass',request,supplier,'Supplier',1000,stock,epoch);
 ASSERT jsonb_typeof(purchase)='object', 'purchase: '||purchase::text;
 order_id:=(purchase->>'id')::uuid;
 PERFORM set_config('test.measured_procurement.order',order_id::text,true);
 PERFORM set_config('test.measured_procurement.supplier',supplier::text,true);
 PERFORM set_config('test.measured_procurement.epoch',epoch::text,true);
 ASSERT inventory.create_measured_purchase(m,store,item,'mass',request,supplier,'Supplier',1000,stock,epoch)=purchase;
 ASSERT inventory.create_measured_purchase(m,store,item,'mass',request,supplier,'Supplier',999,stock,epoch)='409'::jsonb;
 ASSERT inventory.create_reviewed_purchase(m,store,item,gen_random_uuid(),supplier,'Supplier',1,stock,epoch)='404'::jsonb;
 ASSERT inventory.purchase_order_page(m,store,item,NULL)='404'::jsonb;
 ASSERT inventory.purchase_lot_page(m,store,item,NULL)='404'::jsonb;
 ASSERT inventory.measured_purchase_page(other,store,item,'mass','orders',NULL,NULL)='404'::jsonb;
 ASSERT inventory.measured_purchase_page(m,store,item,'volume','orders',NULL,NULL)='404'::jsonb;
 ASSERT inventory.measured_purchase_page(m,store,item,'mass','orders',NULL,NULL)->0->>'id'=order_id::text;
 received:=inventory.receive_measured_purchase(m,store,item,'mass',order_id,receipt_id,stock,branch,300,'delivery-1','LOT',expiry);
 ASSERT received->'receipt'->>'stockId'=stock::text AND received->'receipt'->>'locationStockId'<>stock::text
  AND received->'lot'->>'stockId'=stock::text AND received->'lot'->>'branchId'=branch::text,
  'branch: '||coalesce(received::text,'null');
 ASSERT inventory.receive_measured_purchase(m,store,item,'mass',order_id,receipt_id,stock,branch,300,'delivery-1','LOT',expiry)=received;
 ASSERT inventory.purchase_receipt_page(m,store,item,order_id,NULL)='404'::jsonb;
 ASSERT inventory.measured_purchase_page(m,store,item,'mass','receipts',order_id,NULL)->0->>'requestId'=receipt_id::text;
 ASSERT inventory.receive_measured_purchase(m,store,item,'mass',order_id,receipt_id,stock,branch,301,'delivery-1','LOT',expiry)='409'::jsonb;
 ASSERT inventory.receive_measured_stock(m,store,item,'mass',receipt_id,stock,300,'delivery-1')='409'::jsonb;
 ASSERT inventory.receive_measured_lot(m,store,item,'mass',receipt_id,stock,300,'delivery-1','LOT',expiry)='409'::jsonb;
 ASSERT inventory.receive_measured_stock(m,store,item,'mass',direct_id,stock,10,'direct')->>'requestId'=direct_id::text;
 ASSERT inventory.receive_measured_purchase(m,store,item,'mass',order_id,direct_id,stock,NULL,10,'direct',NULL,NULL)='409'::jsonb;
 ASSERT inventory.receive_measured_purchase(m,store,item,'mass',order_id,gen_random_uuid(),stock,NULL,701,'over',NULL,NULL)='409'::jsonb;
 ASSERT inventory.receive_measured_lot(m,store,item,'mass',gen_random_uuid(),stock,1,'direct-lot','SHARED',expiry)->'lot' IS NOT NULL;
 ASSERT inventory.receive_measured_purchase(m,store,item,'mass',order_id,gen_random_uuid(),stock,NULL,1,'bad-lot','SHARED',expiry+1)='409'::jsonb;
 ASSERT inventory.receive_measured_purchase(m,store,item,'mass',order_id,gen_random_uuid(),stock,NULL,1,'shared-lot','SHARED',expiry)->'lot'->>'lotCode'='SHARED';
 ASSERT inventory.receive_measured_lot(m,store,item,'mass',gen_random_uuid(),stock,1,'bad-direct','LOT',expiry+1)='409'::jsonb;
 rejection:=inventory.reject_measured_purchase(m,store,item,'mass',order_id,reject_id,stock,100,'rejected','damaged');
 ASSERT rejection->>'quantity'='100' AND inventory.reject_measured_purchase(m,store,item,'mass',order_id,reject_id,stock,100,'rejected','damaged')=rejection;
 ASSERT inventory.reject_measured_purchase(m,store,item,'mass',order_id,reject_id,stock,101,'rejected','damaged')='409'::jsonb;
 cancellation:=inventory.cancel_measured_purchase(m,store,item,'mass',order_id,cancel_id,stock,699);
 ASSERT cancellation->>'cancelled'='699', 'cancel: '||coalesce(cancellation::text,'null');
 ASSERT inventory.cancel_measured_purchase(m,store,item,'mass',order_id,cancel_id,stock,699)=cancellation;
 ASSERT inventory.receive_measured_purchase(m,store,item,'mass',order_id,receipt_id,stock,branch,300,'delivery-1','LOT',expiry)=received;
 ASSERT inventory.receive_measured_purchase(m,store,item,'mass',order_id,gen_random_uuid(),stock,NULL,1,'late',NULL,NULL)='409'::jsonb;
 ASSERT inventory.measured_purchase_page(m,store,item,'mass','lots',NULL,NULL)->0 IS NOT NULL;
 ASSERT inventory.measured_purchase_page(m,store,item,'mass','rejections',order_id,NULL)->0=rejection;
 ASSERT inventory.purchase_lot_search(m,store,'LOT',NULL)='[]'::jsonb;
 another:=(inventory.create_measured_purchase(m,store,item,'mass',gen_random_uuid(),supplier,'Supplier',2,stock,epoch)->>'id')::uuid;
 ASSERT inventory.receive_measured_purchase(m,store,item,'mass',another,receipt_id,stock,branch,300,'delivery-1','LOT',expiry)='409'::jsonb;
 ASSERT inventory.receive_measured_purchase(m,store,item,'mass',another,central_id,stock,NULL,1,'central',NULL,NULL)
  ->'receipt'->>'requestId'=central_id::text;
 ASSERT inventory.receive_measured_stock(m,store,item,'mass',central_id,stock,1,'central')='409'::jsonb;
 ASSERT inventory.receive_measured_lot(m,store,item,'mass',central_id,stock,1,'central','CENTRAL',expiry)='409'::jsonb;
 PERFORM inventory.set_supplier_active(m,store,supplier,1,false);
 ASSERT inventory.create_measured_purchase(m,store,item,'mass',request,supplier,'Supplier',1000,stock,epoch)=purchase;
 ASSERT inventory.create_measured_purchase(m,store,item,'mass',gen_random_uuid(),supplier,'Supplier',1,stock,epoch)='409'::jsonb;
 ASSERT NOT has_function_privilege('scope_runtime','inventory.receive_purchase_lot_legacy(uuid,bigint,bigint,uuid,uuid,uuid,uuid,integer,text,text,date)','EXECUTE');
 ASSERT NOT has_table_privilege('scope_runtime','inventory.purchase_orders','SELECT,INSERT,UPDATE,DELETE');
END;
$$;
RESET ROLE;
UPDATE identity.store_access_grants SET revoked_at=clock_timestamp()
 WHERE person_id=932902 AND store_id=current_setting('test.measured_procurement.store')::bigint;
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE m uuid:='93290200-0000-4000-8000-000000000002';
 s bigint:=current_setting('test.measured_procurement.store')::bigint;
 i bigint:=current_setting('test.measured_procurement.item')::bigint;
 stock uuid:=current_setting('test.measured_procurement.stock')::uuid;
 order_id uuid:=current_setting('test.measured_procurement.order')::uuid;
BEGIN
 ASSERT inventory.create_measured_purchase(m,s,i,'mass',current_setting('test.measured_procurement.request')::uuid,
  current_setting('test.measured_procurement.supplier')::uuid,'Supplier',1000,stock,
  current_setting('test.measured_procurement.epoch')::bigint)='404'::jsonb;
 ASSERT inventory.receive_measured_purchase(m,s,i,'mass',order_id,gen_random_uuid(),stock,NULL,1,'late',NULL,NULL)='404'::jsonb;
 ASSERT inventory.measured_purchase_page(m,s,i,'mass','orders',NULL,NULL)='404'::jsonb;
END;
$$;
ROLLBACK;
