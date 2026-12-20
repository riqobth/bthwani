\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (96601),(96602),(96603);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('96601000-0000-4000-8000-000000000001',96601),
 ('96602000-0000-4000-8000-000000000002',96602),
 ('96603000-0000-4000-8000-000000000003',96603);
INSERT INTO operators.operators(id,person_id,state) VALUES (96601,96601,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (96602,96602,'active'),(96603,96603,'active');
DO $$
DECLARE op uuid:='96601000-0000-4000-8000-000000000001'; m uuid:='96602000-0000-4000-8000-000000000002';
 other uuid:='96603000-0000-4000-8000-000000000003'; store bigint; item bigint; stock uuid; order_id uuid;
 req uuid:=gen_random_uuid(); expiry date:=timezone('Asia/Aden',clock_timestamp())::date+30; out jsonb; again jsonb;
BEGIN
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر دفعات');
 PERFORM merchants.save_draft(m,store,1,'متجر دفعات','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 item:=catalog.create_item(m,store,gen_random_uuid(),'حليب','قطعة',0,'YER',10,true);
 order_id:=(inventory.create_purchase_order(m,store,item,gen_random_uuid(),'مورد',10)->>'id')::uuid;
 SELECT stock_id INTO stock FROM inventory.purchase_orders WHERE id=order_id;
 ASSERT inventory.receive_purchase_lot(other,store,item,order_id,req,stock,NULL,2,'ref-1','LOT-1',expiry)='404'::jsonb;
 out:=inventory.receive_purchase_lot(m,store,item,order_id,req,stock,NULL,2,'ref-1','LOT-1',expiry);
 ASSERT out->'lot'->>'lotCode'='LOT-1' AND out->'lot'->>'quantity'='2';
 again:=inventory.receive_purchase_lot(m,store,item,order_id,req,stock,NULL,2,'ref-1','LOT-1',expiry);
 ASSERT again=out;
 ASSERT inventory.receive_purchase_lot(m,store,item,order_id,req,stock,NULL,2,'ref-1','LOT-2',expiry)='409'::jsonb;
 ASSERT inventory.receive_purchase_order(m,store,item,order_id,req,stock,NULL,2,'ref-1')='409'::jsonb;
 ASSERT inventory.receive_purchase_lot(m,store,item,order_id,gen_random_uuid(),stock,NULL,1,'ref-2','LOT-1',expiry+1)='409'::jsonb;
 ASSERT inventory.receive_purchase_lot(m,store,item,order_id,gen_random_uuid(),stock,NULL,20,'ref-3','LOT-3',expiry)='409'::jsonb;
 ASSERT inventory.purchase_lot_page(m,store,item,NULL)=jsonb_build_array(out->'lot');
 ASSERT inventory.purchase_lot_page(other,store,item,NULL)='404'::jsonb;
 ASSERT NOT has_table_privilege('scope_runtime','inventory.purchase_receipt_lots','SELECT,INSERT,UPDATE,DELETE');
END;
$$;
ROLLBACK;
