\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (96801),(96802),(96803),(96804);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('96801000-0000-4000-8000-000000000001',96801),
 ('96802000-0000-4000-8000-000000000002',96802),
 ('96803000-0000-4000-8000-000000000003',96803),
 ('96804000-0000-4000-8000-000000000004',96804);
INSERT INTO operators.operators(id,person_id,state) VALUES (96801,96801,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (96802,96802,'active'),(96803,96803,'active');
DO $$
DECLARE op uuid:='96801000-0000-4000-8000-000000000001'; m uuid:='96802000-0000-4000-8000-000000000002';
 other uuid:='96803000-0000-4000-8000-000000000003'; store bigint; item bigint; stock_key uuid; ord uuid;
 req uuid:=gen_random_uuid(); result jsonb; p jsonb;
BEGIN
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر الرفض');
 PERFORM merchants.save_draft(m,store,1,'متجر الرفض','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 item:=catalog.create_item(m,store,gen_random_uuid(),'صنف الرفض','قطعة',0,'YER',10,true);
 SELECT stock_id INTO stock_key FROM catalog.store_items WHERE id=item;
 p:=inventory.create_purchase_order(m,store,item,gen_random_uuid(),'مورد',5);
 ord:=(p->>'id')::uuid;
 ASSERT inventory.reject_purchase_delivery(other,store,item,ord,req,stock_key,2,'delivery','تالف')='404'::jsonb;
 ASSERT inventory.reject_purchase_delivery(m,store,item,ord,req,stock_key,6,'delivery','تالف')='409'::jsonb;
 result:=inventory.reject_purchase_delivery(m,store,item,ord,req,stock_key,2,'delivery','تالف');
 ASSERT result->>'quantity'='2';
 ASSERT inventory.reject_purchase_delivery(m,store,item,ord,req,stock_key,2,'delivery','تالف')=result;
 ASSERT inventory.reject_purchase_delivery(m,store,item,ord,req,stock_key,1,'delivery','تالف')='409'::jsonb;
 ASSERT inventory.reject_purchase_delivery(m,store,item,ord,gen_random_uuid(),stock_key,2,'delivery','تالف')='409'::jsonb;
 ASSERT inventory.purchase_rejection_page(m,store,item,ord,NULL)->0=result;
 ASSERT inventory.purchase_rejection_page(other,store,item,ord,NULL)='404'::jsonb;
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=stock_key)=10;
 PERFORM inventory.receive_purchase_order(m,store,item,ord,gen_random_uuid(),stock_key,NULL,5,'replacement');
 ASSERT inventory.reject_purchase_delivery(m,store,item,ord,gen_random_uuid(),stock_key,1,'later','تالف')='409'::jsonb;
 ASSERT inventory.reject_purchase_delivery(m,store,item,ord,req,stock_key,2,'delivery','تالف')=result;
END $$;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 ASSERT NOT has_table_privilege('scope_runtime','inventory.purchase_delivery_rejections','SELECT,INSERT,UPDATE,DELETE');
END $$;
ROLLBACK;
