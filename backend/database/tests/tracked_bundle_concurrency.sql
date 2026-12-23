\set ON_ERROR_STOP on
BEGIN;
INSERT INTO identity.people(id) VALUES (924011),(924012);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('92401100-0000-4000-8000-000000000001',924011),('92401200-0000-4000-8000-000000000002',924012);
INSERT INTO operators.operators(id,person_id,state) VALUES (924011,924011,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (924012,924012,'active');
DO $$
DECLARE op uuid:='92401100-0000-4000-8000-000000000001'; m uuid:='92401200-0000-4000-8000-000000000002';
 store bigint; source bigint; output bigint; stock_key uuid; po uuid;
BEGIN
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر التجميع المتزامن');
 PERFORM merchants.save_draft(m,store,1,'متجر التجميع المتزامن','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 source:=catalog.create_item(m,store,gen_random_uuid(),'مصدر متزامن','قطعة',100,'YER',0,true);
 output:=catalog.create_item(m,store,gen_random_uuid(),'ناتج متزامن','حزمة',100,'YER',0,true);
 SELECT stock_id INTO stock_key FROM catalog.store_items WHERE id=source;
 PERFORM catalog.save_bundle_recipe(m,store,gen_random_uuid(),'تجميع متزامن',ARRAY[source],ARRAY[2]);
 po:=(inventory.create_purchase_order(m,store,source,gen_random_uuid(),'مورد',4)->>'id')::uuid;
 PERFORM inventory.receive_purchase_lot(m,store,source,po,gen_random_uuid(),stock_key,NULL,4,'a','A',current_date+10);
END;
$$;
COMMIT;
