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
 j:=catalog.create_measured_shared_offer(m,store,v,key,'عبوة 300 غ',300,'YER',10,true,'mass',300,3000,1000);
 item:=(j->>'itemId')::bigint;
 SELECT stock_id,revision INTO stock_key,rev FROM catalog.store_items WHERE id=item;
 ASSERT catalog.fixed_pack_comparison(stock_key,300)='{"kind":"mass","priceMinor":1000}'::jsonb;
 ASSERT catalog.fixed_pack_comparison(stock_key,0)='{"kind":"mass","priceMinor":0}'::jsonb;
 ASSERT catalog.fixed_pack_comparison(stock_key,1) IS NULL;
 ASSERT catalog.fixed_pack_comparison(stock_key,9007199254740991) IS NULL;
 city:=geography.create_city(op,'YE','مدينة العبوات');
 area:=geography.create_service_area(op,city,'منطقة العبوات');
 PERFORM merchants.save_draft(m,store,1,'متجر العبوات','مدينة العبوات','شارع','مخبز','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish_direct','');
 PERFORM merchants.set_store_availability(m,store,1,true,'',true,true,next_service_area_ids=>ARRAY[area]::bigint[]);
 ASSERT catalog.public_central_catalogue(store)->0->'comparisonPrice'='{"kind":"mass","priceMinor":1000}'::jsonb;
 ASSERT catalog.public_catalogue_with_pickup(store)->0->'comparisonPrice'='{"kind":"mass","priceMinor":1000}'::jsonb;
 ASSERT catalog.public_catalogue_page(store,0)->0->'comparisonPrice'='{"kind":"mass","priceMinor":1000}'::jsonb;
 ASSERT catalog.update_item(m,store,item,rev,'منتج العبوة · قياس','عبوة 300 غ',1,'YER',10,true)>rev;
 ASSERT NOT (catalog.public_catalogue_page(store,0)->0 ? 'comparisonPrice');
 j:=catalog.save_shared_product(op,0,0,'منتج قديم','','قطعة','{}','');
 j:=catalog.create_shared_catalogue_offer(m,store,(j->>'variantId')::bigint,gen_random_uuid(),'عبوة 300 غ',300,'YER',10,true);
 SELECT stock_id INTO stock_key FROM catalog.store_items WHERE id=(j->>'itemId')::bigint;
 ASSERT catalog.fixed_pack_comparison(stock_key,300) IS NULL;
END $$;
ROLLBACK;
