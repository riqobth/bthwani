\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (96701),(96702),(96703);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('96701000-0000-4000-8000-000000000001',96701),
 ('96702000-0000-4000-8000-000000000002',96702),
 ('96703000-0000-4000-8000-000000000003',96703);
INSERT INTO operators.operators(id,person_id,state) VALUES (96701,96701,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (96702,96702,'active'),(96703,96703,'active');
DO $$
DECLARE op uuid:='96701000-0000-4000-8000-000000000001'; m uuid:='96702000-0000-4000-8000-000000000002';
 other uuid:='96703000-0000-4000-8000-000000000003'; store bigint; item bigint; item2 bigint; stock uuid; stock2 uuid;
 po uuid; po2 uuid; page jsonb; older jsonb; boundary uuid; i integer;
BEGIN
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر البحث');
 PERFORM merchants.save_draft(m,store,1,'متجر البحث','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 item:=catalog.create_item(m,store,gen_random_uuid(),'حليب','قطعة',0,'YER',10,true);
 item2:=catalog.create_item(m,store,gen_random_uuid(),'جبن','قطعة',0,'YER',10,true);
 SELECT stock_id INTO stock FROM catalog.store_items WHERE id=item;
 SELECT stock_id INTO stock2 FROM catalog.store_items WHERE id=item2;
 po:=(inventory.create_purchase_order(m,store,item,gen_random_uuid(),'مورد',102)->>'id')::uuid;
 po2:=(inventory.create_purchase_order(m,store,item2,gen_random_uuid(),'مورد',1)->>'id')::uuid;
 FOR i IN 1..101 LOOP
  ASSERT jsonb_typeof(inventory.receive_purchase_lot(m,store,item,po,gen_random_uuid(),stock,NULL,1,'ref-'||i,'LOT-A',NULL))='object';
 END LOOP;
 PERFORM inventory.receive_purchase_lot(m,store,item,po,gen_random_uuid(),stock,NULL,1,'ref-other','LOT-B',NULL);
 PERFORM inventory.receive_purchase_lot(m,store,item2,po2,gen_random_uuid(),stock2,NULL,1,'ref-second','LOT-A',NULL);
 ASSERT inventory.purchase_lot_search(other,store,'LOT-A',NULL)='404'::jsonb;
 ASSERT inventory.purchase_lot_search(m,store,' ',NULL)='400'::jsonb;
 page:=inventory.purchase_lot_search(m,store,'LOT-A',NULL);
 ASSERT jsonb_array_length(page)=100;
 boundary:=(page->99->>'requestId')::uuid;
 older:=inventory.purchase_lot_search(m,store,'LOT-A',boundary);
 ASSERT jsonb_array_length(older)=2;
 ASSERT NOT EXISTS(SELECT FROM jsonb_array_elements(page) a JOIN jsonb_array_elements(older) b
  ON a->>'requestId'=b->>'requestId');
 ASSERT inventory.purchase_lot_search(m,store,'LOT-B',boundary)='404'::jsonb;
 ASSERT inventory.purchase_lot_search(m,store,'missing',NULL)='[]'::jsonb;
 ASSERT (SELECT count(DISTINCT x->>'itemId') FROM jsonb_array_elements(page||older) x)=2;
 ASSERT NOT has_table_privilege('scope_runtime','inventory.purchase_receipt_lots','SELECT,INSERT,UPDATE,DELETE');
END;
$$;
ROLLBACK;
