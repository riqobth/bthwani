\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (98101),(98102),(98103);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('98101000-0000-4000-8000-000000000001',98101),
 ('98102000-0000-4000-8000-000000000001',98102),
 ('98103000-0000-4000-8000-000000000001',98103);
INSERT INTO operators.operators(id,person_id,state) VALUES (98101,98101,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (98102,98102,'active'),(98103,98103,'active');
DO $$
DECLARE op uuid:='98101000-0000-4000-8000-000000000001';
 merchant uuid:='98102000-0000-4000-8000-000000000001';
 other uuid:='98103000-0000-4000-8000-000000000001';
 request uuid:=gen_random_uuid(); purchase uuid:=gen_random_uuid(); supplier_id uuid; store bigint; item bigint;
 s jsonb; p jsonb;
BEGIN
 store:=merchants.create_draft(merchant,gen_random_uuid(),'متجر المورد');
 PERFORM merchants.save_draft(merchant,store,1,'متجر المورد','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 item:=catalog.create_item(merchant,store,gen_random_uuid(),'صنف المورد','قطعة',0,'YER',10,true);
 ASSERT inventory.create_supplier(other,store,request,'المورد')='404'::jsonb;
 s:=inventory.create_supplier(merchant,store,request,'المورد');
 supplier_id:=(s->>'id')::uuid;
 ASSERT inventory.create_supplier(merchant,store,request,'المورد')=s;
 ASSERT inventory.create_supplier(merchant,store,gen_random_uuid(),'المورد')='409'::jsonb;
 ASSERT inventory.supplier_page(other,store,NULL)='404'::jsonb;
 p:=inventory.create_supplier_purchase(merchant,store,item,purchase,supplier_id,'المورد',4);
 ASSERT p->>'supplierId'=supplier_id::text;
 ASSERT inventory.create_supplier_purchase(merchant,store,item,purchase,supplier_id,'المورد',4)=p;
 ASSERT inventory.create_purchase_order(merchant,store,item,purchase,'المورد',4)='409'::jsonb;
 ASSERT inventory.purchase_order_page(merchant,store,item,NULL)->0->>'supplierId'=supplier_id::text;
 s:=inventory.set_supplier_active(merchant,store,supplier_id,1,false);
 ASSERT NOT (s->>'active')::boolean AND inventory.set_supplier_active(merchant,store,supplier_id,1,false)=s;
 ASSERT inventory.create_supplier_purchase(merchant,store,item,gen_random_uuid(),supplier_id,'المورد',1)='409'::jsonb;
 ASSERT inventory.create_supplier_purchase(merchant,store,item,purchase,supplier_id,'المورد',4)=p;
END $$;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 ASSERT NOT has_table_privilege('scope_runtime','inventory.suppliers','SELECT,INSERT,UPDATE,DELETE');
 ASSERT has_function_privilege('scope_runtime','inventory.create_supplier_purchase(uuid,bigint,bigint,uuid,uuid,text,integer)','EXECUTE');
END $$;
ROLLBACK;
