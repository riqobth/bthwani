\set ON_ERROR_STOP on
BEGIN;
INSERT INTO identity.people(id) VALUES (96911),(96912),(96913);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('96911000-0000-4000-8000-000000000001',96911),('96912000-0000-4000-8000-000000000002',96912);
INSERT INTO operators.operators(id,person_id,state) VALUES (96911,96911,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (96912,96912,'active');
DO $$
DECLARE op uuid:='96911000-0000-4000-8000-000000000001'; m uuid:='96912000-0000-4000-8000-000000000002';
 store bigint; item bigint; stock_key uuid; po uuid;
BEGIN
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر التزامن');
 PERFORM merchants.save_draft(m,store,1,'متجر التزامن','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 item:=catalog.create_item(m,store,gen_random_uuid(),'حليب','قطعة',0,'YER',0,true);
 SELECT stock_id INTO stock_key FROM catalog.store_items WHERE id=item;
 po:=(inventory.create_purchase_order(m,store,item,gen_random_uuid(),'مورد',4)->>'id')::uuid;
 PERFORM inventory.receive_purchase_lot(m,store,item,po,gen_random_uuid(),stock_key,NULL,2,'a','A',current_date+10);
 PERFORM inventory.receive_purchase_lot(m,store,item,po,gen_random_uuid(),stock_key,NULL,2,'b','B',current_date+20);
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES(9691101,gen_random_uuid(),96913,store,'pending','YER',0);
 PERFORM inventory.reserve(9691101,stock_key,'قطعة',2);
 UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date-1
 WHERE root_stock_id=stock_key AND code='A';
END;
$$;
COMMIT;
