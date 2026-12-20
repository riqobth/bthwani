\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (96501),(96502);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('96501000-0000-4000-8000-000000000001',96501),('96502000-0000-4000-8000-000000000002',96502);
INSERT INTO operators.operators(id,person_id,state) VALUES (96501,96501,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (96502,96502,'active');
DO $$
DECLARE op uuid:='96501000-0000-4000-8000-000000000001'; m uuid:='96502000-0000-4000-8000-000000000002';
 branch uuid:=gen_random_uuid(); req uuid:=gen_random_uuid(); store bigint; item bigint; city bigint; area bigint;
 stock uuid; order_id uuid; out jsonb; expiry date:=timezone('Asia/Aden',clock_timestamp())::date+30;
BEGIN
 city:=geography.create_city(op,'YE','مدينة الدفعة');
 area:=geography.create_service_area(op,city,'منطقة الدفعة');
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر الدفعة');
 PERFORM merchants.save_draft(m,store,1,'متجر الدفعة','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 item:=catalog.create_item(m,store,gen_random_uuid(),'حليب','قطعة',0,'YER',10,true);
 PERFORM merchants.save_store_branch(m,store,branch,0,'فرع الدفعة','شارع الفرع',area,true);
 order_id:=(inventory.create_purchase_order(m,store,item,gen_random_uuid(),'مورد',3)->>'id')::uuid;
 SELECT stock_id INTO stock FROM catalog.store_items WHERE id=item;
 out:=inventory.receive_purchase_lot(m,store,item,order_id,req,stock,branch,1,'branch-ref','LOT-B',expiry);
 ASSERT out->'lot'->>'stockId'=stock::text AND out->'lot'->>'branchId'=branch::text;
 ASSERT out->'receipt'->>'locationStockId'<>stock::text;
 ASSERT inventory.receive_purchase_lot(m,store,item,order_id,req,stock,branch,1,'branch-ref','LOT-B',expiry)=out;
 ASSERT inventory.purchase_lot_page(m,store,item,NULL)=jsonb_build_array(out->'lot');
END;
$$;
ROLLBACK;
