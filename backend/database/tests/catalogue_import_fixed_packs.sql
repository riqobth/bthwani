\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (93151),(93152),(93153);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('93151000-0000-4000-8000-000000000001',93151),
 ('93152000-0000-4000-8000-000000000001',93152),
 ('93153000-0000-4000-8000-000000000001',93153);
INSERT INTO operators.operators(id,person_id,state) VALUES (93151,93151,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (93152,93152,'active'),(93153,93153,'active');
DO $$
DECLARE fixture_category bigint; category_product jsonb; op uuid:='93151000-0000-4000-8000-000000000001';
 owner uuid:='93152000-0000-4000-8000-000000000001';
 other uuid:='93153000-0000-4000-8000-000000000001';
 store bigint; variant bigint; legacy bigint; item bigint; stock_key uuid; job uuid:=gen_random_uuid();
 input jsonb; command jsonb; commands jsonb; result jsonb; city bigint; area bigint; created_order bigint;
BEGIN
 fixture_category:=(catalog.manage_product_category(op,'create',0,gen_random_uuid(),NULL,jsonb_build_object('nameAr','اختبار التصنيف '||gen_random_uuid()::text,'nameEn','','aliases','[]'::jsonb,
  'active',true,'parentId',NULL,'sortOrder',0,'icon','grid'))->>'id')::bigint;
 ASSERT fixture_category>0;
 store:=merchants.create_draft(owner,gen_random_uuid(),'متجر استيراد القياس');
 category_product:=catalog.save_shared_product(op,0,0,'منتج قياس مستورد','','قطعة','{}','');
 PERFORM catalog.assign_product_category(op,(category_product->>'productId')::bigint,1,fixture_category);
 variant:=(category_product->>'variantId')::bigint;
 category_product:=catalog.save_shared_product(op,0,0,'منتج عادي مستورد','','قطعة','{}','');
 PERFORM catalog.assign_product_category(op,(category_product->>'productId')::bigint,1,fixture_category);
 legacy:=(category_product->>'variantId')::bigint;
 input:=jsonb_build_object('requestId',gen_random_uuid(),'variantId',variant,'unit','عبوة 250 غ',
  'priceMinor',300,'currency','YER','stockQty',10,'available',true,
  'measurement',jsonb_build_object('kind','mass','baseAmount',250,'availableBase',2500,'rateMinor',1200));
 command:=jsonb_build_object('title','منتج قياس مستورد · قطعة','input',input);
 commands:=jsonb_build_array(command);
 ASSERT catalog.offer_import_job(other,store,'create',job,commands,NULL) IS NULL;
 ASSERT catalog.offer_import_job(owner,store,'create',job,
  jsonb_set(commands,'{0,input,measurement,kind}','"unknown"'),NULL)='400'::jsonb;
 ASSERT catalog.offer_import_job(owner,store,'create',job,
  jsonb_set(commands,'{0,input,measurement,availableBase}','2501'),NULL)='400'::jsonb;
 ASSERT catalog.offer_import_job(owner,store,'create',job,
  jsonb_set(commands,'{0,input,measurement,rateMinor}','1201'),NULL)='400'::jsonb;
 ASSERT catalog.offer_import_job(owner,store,'create',job,
  jsonb_set(commands,'{0,input,measurement,baseAmount}','9007199254740992'),NULL)='400'::jsonb;
 ASSERT catalog.offer_import_job(owner,store,'create',job,
  jsonb_set(commands,'{0,input,measurement}', 'null'),NULL)='400'::jsonb;
 ASSERT catalog.offer_import_job(owner,store,'create',job,
  jsonb_build_array(command||jsonb_build_object('update',
   jsonb_build_object('itemId',1,'title','existing','revision','1'))),NULL)='400'::jsonb;
 ASSERT catalog.offer_import_job(owner,store,'create',job,
  jsonb_build_array(command,command),NULL)='400'::jsonb;
 ASSERT catalog.offer_import_job(owner,store,'create',job,
  jsonb_build_array(command,jsonb_set(command,'{input,requestId}',to_jsonb(gen_random_uuid()::text))),NULL)='400'::jsonb;
 ASSERT catalog.offer_import_job(owner,store,'create',job,
  jsonb_set(commands,'{0,input,measurement,extra}','true'),NULL)='400'::jsonb;
 ASSERT catalog.offer_import_job(owner,store,'create',job,
  jsonb_set(commands,'{0,input,unit}','"عبوة 250 مل"'),NULL)='400'::jsonb;
 -- An ordinary row remains accepted beside the measured row.
 commands:=commands||jsonb_build_array(jsonb_build_object('title','منتج عادي مستورد · قطعة','input',
  jsonb_build_object('requestId',gen_random_uuid(),'variantId',legacy,'unit','قطعة',
   'priceMinor',50,'currency','YER','stockQty',3,'available',true)));
 result:=catalog.offer_import_job(owner,store,'create',job,commands,NULL);
 ASSERT result->>'next'='0' AND result->'commands'=commands;
 ASSERT catalog.offer_import_job(owner,store,'create',job,commands,NULL)=result;
 ASSERT catalog.offer_import_job(owner,store,'create',job,
  jsonb_set(jsonb_set(commands,'{0,input,measurement,rateMinor}','2400'),'{0,input,priceMinor}','600'),NULL)='409'::jsonb;
 ASSERT catalog.offer_import_job(owner,store,'create',job,
  jsonb_set(commands,'{0,input,measurement,rateMinor}','1201'),NULL)='400'::jsonb;
 ASSERT catalog.offer_import_job(other,store,'advance',job,NULL,0) IS NULL;
 result:=catalog.offer_import_job(owner,store,'advance',job,NULL,0);
 ASSERT result->>'next'='1' AND catalog.offer_import_job(owner,store,'advance',job,NULL,0)=result;
 SELECT id,stock_id INTO item,stock_key FROM catalog.store_items WHERE store_id=store AND request_id=(input->>'requestId')::uuid;
 ASSERT item>0 AND EXISTS(SELECT FROM inventory.fixed_sale_packs WHERE stock_id=stock_key AND kind='mass' AND base_amount=250);
 ASSERT catalog.fixed_pack_comparison(stock_key,300)='{"kind":"mass","priceMinor":1200}'::jsonb;
 result:=catalog.offer_import_job(owner,store,'advance',job,NULL,1);
 ASSERT result->>'next'='2' AND result->'rejection'='null'::jsonb;
 ASSERT catalog.offer_import_job(owner,store,'close',job,NULL,2)->>'closed'='true';
 city:=geography.create_city(op,'YE','مدينة استيراد القياس');
 area:=geography.create_service_area(op,city,'منطقة استيراد القياس');
 ASSERT merchants.save_categorized_draft(owner,store,1,'متجر استيراد القياس','مدينة استيراد القياس','شارع',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='البقالات والسوبر ماركت'),'submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 ASSERT merchants.set_store_availability(owner,store,1,true,'',true,true,next_service_area_ids=>ARRAY[area]::bigint[])=2;
 created_order:=commerce.create_order(other,store,gen_random_uuid(),ARRAY[item]::bigint[],ARRAY[2]);
 ASSERT created_order>0;
 ASSERT EXISTS(SELECT FROM commerce.order_pack_measurements WHERE order_id=created_order AND item_id=item
  AND kind='mass' AND base_amount=250);
 ASSERT EXISTS(SELECT FROM inventory.stock WHERE id=stock_key AND available_qty=8);
 ASSERT commerce.cancel_customer_order(other,created_order,1)=2;
 ASSERT EXISTS(SELECT FROM inventory.stock WHERE id=stock_key AND available_qty=10);
 -- Revocation blocks readback and mutation of the prior job.
 UPDATE identity.store_access_grants SET revoked_at=now() WHERE store_id=store;
 ASSERT catalog.offer_import_job(owner,store,'read',job,NULL,NULL) IS NULL;
 ASSERT catalog.offer_import_job(owner,store,'advance',job,NULL,0) IS NULL;
END;
$$;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 ASSERT has_function_privilege('scope_runtime','catalog.offer_import_job(uuid,bigint,text,uuid,jsonb,integer)','EXECUTE');
 ASSERT NOT has_function_privilege('scope_runtime','catalog.valid_import_fixed_pack(jsonb)','EXECUTE');
 ASSERT NOT has_table_privilege('scope_runtime','inventory.fixed_sale_packs','SELECT,INSERT,UPDATE,DELETE');
END $$;
ROLLBACK;
