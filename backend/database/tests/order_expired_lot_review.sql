\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (96801),(96802),(96803),(96804);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('96801000-0000-4000-8000-000000000001',96801),('96802000-0000-4000-8000-000000000002',96802),
 ('96803000-0000-4000-8000-000000000003',96803),('96804000-0000-4000-8000-000000000004',96804);
INSERT INTO operators.operators(id,person_id,state) VALUES (96801,96801,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (96802,96802,'active'),(96803,96803,'active');
DO $$
DECLARE op uuid:='96801000-0000-4000-8000-000000000001'; m uuid:='96802000-0000-4000-8000-000000000002';
 other uuid:='96803000-0000-4000-8000-000000000003'; store bigint; item bigint; stock uuid; po uuid;
 order_key bigint:=9680101; lot uuid; page jsonb; cursor_id uuid; n integer;
BEGIN
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر المراجعة');
 PERFORM merchants.save_draft(m,store,1,'متجر المراجعة','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 item:=catalog.create_item(m,store,gen_random_uuid(),'حليب','قطعة',0,'YER',0,true);
 SELECT stock_id INTO stock FROM catalog.store_items WHERE id=item;
 po:=(inventory.create_purchase_order(m,store,item,gen_random_uuid(),'مورد',2)->>'id')::uuid;
 PERFORM inventory.receive_purchase_lot(m,store,item,po,gen_random_uuid(),stock,NULL,2,'a','A',current_date+10);
 SELECT id INTO lot FROM inventory.stock_lots WHERE root_stock_id=stock;
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES(order_key,gen_random_uuid(),96804,store,'pending','YER',0);
 PERFORM inventory.reserve(order_key,stock,'قطعة',2);
 ASSERT inventory.owner_order_stock_review(m,store,order_key,NULL)=jsonb_build_object('orderId',order_key,'lots','[]'::jsonb,'next',NULL);
 po:=(inventory.create_purchase_order(m,store,item,gen_random_uuid(),'مورد',101)->>'id')::uuid;
 FOR n IN 1..101 LOOP
  PERFORM inventory.receive_purchase_lot(m,store,item,po,gen_random_uuid(),stock,NULL,1,'a'||n,'P'||n,current_date+20);
 END LOOP;
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES(order_key+1,gen_random_uuid(),96804,store,'pending','YER',0);
 PERFORM inventory.reserve(order_key+1,stock,'قطعة',101);
 UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date-1
 WHERE root_stock_id=stock AND code LIKE 'P%';
 page:=inventory.owner_order_stock_review(m,store,order_key+1,NULL);
 ASSERT jsonb_array_length(page->'lots')=100;
 cursor_id:=(page->>'next')::uuid;
 ASSERT cursor_id=(page->'lots'->99->>'lotId')::uuid;
 page:=inventory.owner_order_stock_review(m,store,order_key+1,cursor_id);
 ASSERT jsonb_array_length(page->'lots')=1 AND page->'next'='null'::jsonb;
 UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date-1 WHERE id=lot;
 ASSERT inventory.owner_order_stock_review(m,store,order_key,NULL)=jsonb_build_object('orderId',order_key,'next',NULL,'lots',
  jsonb_build_array(jsonb_build_object('lotId',lot,'code','A','unit','قطعة','quantity',2,
   'expiresOn',to_char(timezone('Asia/Aden',clock_timestamp())::date-1,'YYYY-MM-DD'))));
 ASSERT inventory.owner_order_stock_review(m,store,order_key,lot)->'lots'='[]'::jsonb;
 ASSERT inventory.owner_order_stock_review(other,store,order_key,NULL)='404'::jsonb;
 ASSERT inventory.owner_order_stock_review(m,store,order_key+2,NULL)='404'::jsonb;
 ASSERT (SELECT status FROM commerce.orders WHERE id=order_key)='pending';
 PERFORM inventory.finish_reservation(order_key,stock,'released');
 ASSERT inventory.owner_order_stock_review(m,store,order_key,NULL)=jsonb_build_object('orderId',order_key,'lots','[]'::jsonb,'next',NULL);
 ASSERT NOT has_table_privilege('scope_runtime','inventory.reservation_lot_allocations','SELECT');
 ASSERT has_function_privilege('scope_runtime','inventory.owner_order_stock_review(uuid,bigint,bigint,uuid)','EXECUTE');
END;
$$;
ROLLBACK;
