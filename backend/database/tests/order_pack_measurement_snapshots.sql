\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (1987701),(1987702),(1987703);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('19877010-0000-4000-8000-000000000001',1987701),
 ('19877020-0000-4000-8000-000000000001',1987702),
 ('19877030-0000-4000-8000-000000000001',1987703);
INSERT INTO operators.operators(id,person_id,state) VALUES (1987701,1987701,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (1987702,1987702,'active'),(1987703,1987703,'active');
DO $$
DECLARE op uuid:='19877010-0000-4000-8000-000000000001';
 m uuid:='19877020-0000-4000-8000-000000000001'; other uuid:='19877030-0000-4000-8000-000000000001';
 store bigint; v bigint; j jsonb; item bigint; stock_key uuid; key uuid:=gen_random_uuid(); legacy_key uuid:=gen_random_uuid(); rev bigint; city bigint; area bigint; created_order bigint;
BEGIN
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر العبوات');
 j:=catalog.save_shared_product(op,0,0,'منتج العبوة','علامة','قياس','{}','');
 v:=(j->>'variantId')::bigint;
 ASSERT catalog.create_measured_shared_offer(other,store,v,key,'عبوة 250 غ',300,'YER',10,true,'mass',250,2500,1200) IS NULL;
 ASSERT catalog.create_measured_shared_offer(m,store,v,key,'عبوة 250 غ',300,'YER',10,true,'mass',250,2501,1200)='400'::jsonb;
 ASSERT catalog.create_measured_shared_offer(m,store,v,key,'عبوة 250 غ',300,'YER',10,true,'mass',250,2500,1201)='400'::jsonb;
 ASSERT catalog.create_measured_shared_offer(m,store,v,key,'عبوة 250 غ',301,'YER',10,true,'mass',250,2500,1200)='400'::jsonb;
 ASSERT catalog.create_measured_shared_offer(m,store,v,key,'عبوة 250 مل',300,'YER',10,true,'mass',250,2500,1200)='400'::jsonb;
 ASSERT catalog.create_measured_shared_offer(m,store,v,key,'عبوة 1 غ',0,'YER',0,true,'mass',0,0,0)='400'::jsonb;
 ASSERT catalog.create_measured_shared_offer(m,store,v,key,'عبوة 1 غ',0,'YER',0,true,'mass',1,9007199254740991,0)='400'::jsonb;
 ASSERT catalog.create_measured_shared_offer(m,store,v,key,'عبوة 9007199254740991 غ',0,'YER',0,true,'mass',9007199254740991,0,9007199254740991)='400'::jsonb;
 j:=catalog.create_measured_shared_offer(m,store,v,key,'عبوة 250 غ',300,'YER',10,true,'mass',250,2500,1200);
 item:=(j->>'itemId')::bigint; ASSERT item>0;
 SELECT stock_id,revision INTO stock_key,rev FROM catalog.store_items WHERE id=item;
 ASSERT EXISTS(SELECT FROM inventory.fixed_sale_packs WHERE stock_id=stock_key AND kind='mass' AND base_amount=250);
 ASSERT catalog.create_measured_shared_offer(m,store,v,key,'عبوة 250 غ',300,'YER',10,true,'mass',250,2500,1200)=j;
 ASSERT catalog.create_measured_shared_offer(m,store,v,key,'عبوة 250 مل',300,'YER',10,true,'volume',250,2500,1200)='409'::jsonb;
 ASSERT catalog.update_item(m,store,item,rev,'منتج العبوة · قياس','عبوة 500 غ',300,'YER',10,true)=-1;
 ASSERT catalog.update_item(m,store,item,rev,'منتج العبوة · قياس','عبوة 250 غ',350,'YER',11,true)>rev;
 ASSERT catalog.create_measured_shared_offer(m,store,v,key,'عبوة 250 غ',300,'YER',10,true,'mass',250,2500,1200)=j;
 BEGIN
  UPDATE inventory.stock SET unit='قطعة' WHERE id=stock_key;
  RAISE EXCEPTION 'Expected fixed pack unit guard';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 ASSERT EXISTS(SELECT FROM inventory.stock WHERE id=stock_key AND unit='عبوة 250 غ' AND available_qty=11);
 city:=geography.create_city(op,'YE','مدينة العبوات');
 area:=geography.create_service_area(op,city,'منطقة العبوات');
 ASSERT merchants.save_draft(m,store,1,'متجر العبوات','مدينة العبوات','شارع','بقالة','submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 ASSERT merchants.set_store_availability(m,store,1,true,'',true,true,next_service_area_ids=>ARRAY[area]::bigint[])=2;
 created_order:=commerce.create_order(other,store,gen_random_uuid(),ARRAY[item]::bigint[],ARRAY[2]);
 ASSERT created_order>0;
 ASSERT EXISTS(SELECT FROM commerce.order_pack_measurements WHERE order_id=created_order AND item_id=item AND kind='mass' AND base_amount=250);
 ASSERT EXISTS(SELECT FROM commerce.customer_order_items WHERE order_id=created_order AND item_id=item AND pack_measurement='{"kind":"mass","baseAmount":250}'::jsonb);
 ASSERT EXISTS(SELECT FROM commerce.store_order_items WHERE order_id=created_order AND item_id=item AND pack_measurement='{"kind":"mass","baseAmount":250}'::jsonb);
 ASSERT EXISTS(SELECT FROM commerce.operator_order_items WHERE order_id=created_order AND item_id=item AND pack_measurement='{"kind":"mass","baseAmount":250}'::jsonb);
 ASSERT EXISTS(SELECT FROM commerce.order_items WHERE order_id=created_order AND item_id=item
  AND unit='عبوة 250 غ' AND unit_price_minor=350 AND quantity=2 AND line_total_minor=700);
 ASSERT EXISTS(SELECT FROM inventory.stock WHERE id=stock_key AND available_qty=9);
 ASSERT commerce.cancel_customer_order(other,created_order,1)=2;
 ASSERT commerce.cancel_customer_order(other,created_order,1)=2;
 ASSERT EXISTS(SELECT FROM inventory.stock WHERE id=stock_key AND available_qty=11);

 j:=catalog.save_shared_product(op,0,0,'منتج قديم','علامة','قياس','{}','');
 v:=(j->>'variantId')::bigint;
 j:=catalog.create_shared_catalogue_offer(m,store,v,legacy_key,'عبوة 250 غ',300,'YER',10,true);
 ASSERT (j->>'itemId')::bigint>0;
 ASSERT catalog.create_measured_shared_offer(m,store,v,legacy_key,'عبوة 250 غ',300,'YER',10,true,'mass',250,2500,1200)='409'::jsonb;
 item:=(j->>'itemId')::bigint;
 created_order:=commerce.create_order(other,store,gen_random_uuid(),ARRAY[item]::bigint[],ARRAY[1]);
 ASSERT created_order>0 AND NOT EXISTS(SELECT FROM commerce.order_pack_measurements WHERE order_id=created_order);
END $$;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 ASSERT has_function_privilege('scope_runtime','catalog.create_measured_shared_offer(uuid,bigint,bigint,uuid,text,bigint,text,integer,boolean,text,bigint,bigint,bigint)','EXECUTE');
 ASSERT NOT has_table_privilege('scope_runtime','commerce.order_pack_measurements','SELECT,INSERT,UPDATE,DELETE');
END $$;
ROLLBACK;
