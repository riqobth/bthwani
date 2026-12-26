\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (8911),(8912);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89110000-0000-4000-8000-000000000001',8911),
 ('89120000-0000-4000-8000-000000000001',8912);
INSERT INTO operators.operators(id,person_id,state) VALUES (8911,8911,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (8912,8912,'active');
DO $$
DECLARE category jsonb:='{"nameAr":"ألبان","nameEn":"Dairy","aliases":["حليب"]}';
BEGIN
 ASSERT catalog.offer_search_score(1,'أرز','كيلو',NULL,'ارز',ARRAY['ارز'])=3;
 ASSERT catalog.offer_search_score(1,'أرز أبيض','كيلو',NULL,'ارز',ARRAY['ارز'])=2;
 ASSERT catalog.offer_search_score(1,'كيس أرز','كيلو',NULL,'ارز',ARRAY['ارز'])=1;
 ASSERT catalog.offer_search_score(1,'منتج','كيلو',category,'dairy',ARRAY['dairy'])=0;
 ASSERT catalog.offer_search_score(1,'منتج','كيلو',category,'منتج حليب',ARRAY['منتج','حليب'])=0;
 ASSERT catalog.offer_search_score(1,'خبز','كيلو',NULL,'خبز حليب',ARRAY['خبز','حليب']) IS NULL;
END;
$$;
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE fixture_category bigint; category_product jsonb;
 op uuid:='89110000-0000-4000-8000-000000000001';
 owner_id uuid:='89120000-0000-4000-8000-000000000001';
 store bigint; variant bigint; item bigint; earlier bigint;
 city bigint; area bigint; label text; rows jsonb; page_items bigint[]:='{}'; page_item bigint;
BEGIN
 fixture_category:=(catalog.manage_product_category(op,'create',0,gen_random_uuid(),NULL,jsonb_build_object('nameAr','اختبار التصنيف '||gen_random_uuid()::text,'nameEn','','aliases','[]'::jsonb,
  'active',true,'parentId',NULL,'sortOrder',0,'icon','grid'))->>'id')::bigint;
 ASSERT fixture_category>0;
 city:=geography.create_city(op,'YE','مدينة البحث النصي');
 area:=geography.create_service_area(op,city,'منطقة البحث النصي');
 category_product:=catalog.save_shared_product(op,0,0,'أَرْز تجربة البحث النصي','','كيلو','{}','');
 PERFORM catalog.assign_product_category(op,(category_product->>'productId')::bigint,1,fixture_category);
 variant:=(category_product->>'variantId')::bigint;
 FOR n IN 1..101 LOOP
  label:='متجر البحث النصي '||n;
  store:=merchants.create_draft(owner_id,gen_random_uuid(),label);
  ASSERT merchants.save_categorized_draft(owner_id,store,1,label,'مدينة البحث النصي','شارع الاختبار',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='البقالات والسوبر ماركت'),'submitted')=2;
  ASSERT merchants.review_submission(op,store,2,'publish','')=3;
  ASSERT merchants.set_store_availability(owner_id,store,1,true,'',true,true,next_service_area_ids=>ARRAY[area]::bigint[])=2;
  ASSERT merchants.set_marketplace_consent(owner_id,store,1,true)=2;
  IF n=1 THEN earlier:=store; END IF;
 END LOOP;
 item:=(catalog.create_shared_catalogue_offer(owner_id,store,variant,gen_random_uuid(),'كيلو',501,'YER',10,true)->>'itemId')::bigint;
 ASSERT (SELECT count(*) FROM merchants.published_stores WHERE id<store)>=100;
 rows:=catalog.marketplace_search_offers('أرز تجربة البحث النصي',0);
 ASSERT jsonb_array_length(rows)=1 AND (rows->0->>'id')::bigint=item,
  'A matching product in the 101st consenting Store must be discoverable';
 ASSERT (catalog.marketplace_search_offers('ارز كيلو',0)->0->>'storeId')::bigint=store;
 ASSERT catalog.marketplace_search_offers('ارز كيلو',1)='[]'::jsonb;
 ASSERT catalog.marketplace_search_offers('أرز غير موجود',0)='[]'::jsonb;
 ASSERT catalog.marketplace_search_offers('ـَ',0)='[]'::jsonb;
 ASSERT (catalog.search_public_store_catalogue(store,true,'ارز')->0->>'id')::bigint=item;
 ASSERT jsonb_array_length(catalog.search_public_store_catalogue(earlier,true,'ارز'))=0;
 ASSERT (catalog.search_public_store_catalogue(store,false,translate(item::text,'0123456789','۰۱۲۳۴۵۶۷۸۹'))->0->>'id')::bigint=item;
 ASSERT NOT has_function_privilege(current_user,'catalog.offer_search_score(bigint,text,text,jsonb,text,text[])','EXECUTE');
 ASSERT merchants.set_marketplace_consent(owner_id,store,2,false)=3;
 ASSERT catalog.marketplace_search_offers('ارز كيلو',0)='[]'::jsonb;
 ASSERT (catalog.search_public_store_catalogue(store,true,'ارز')->0->>'id')::bigint=item;
 FOR n IN 1..26 LOOP
  label:='بند اختبار الترقيم '||n;
  category_product:=catalog.save_shared_product(op,0,0,label,'','قطعة','{}','');
  PERFORM catalog.assign_product_category(op,(category_product->>'productId')::bigint,1,fixture_category);
  variant:=(category_product->>'variantId')::bigint;
  page_item:=(catalog.create_shared_catalogue_offer(owner_id,earlier,variant,gen_random_uuid(),'قطعة',501,'YER',
                                  CASE WHEN n=26 THEN 0 ELSE 10 END,true)->>'itemId')::bigint;
  IF n<26 THEN page_items:=array_append(page_items,page_item); END IF;
 END LOOP;
 rows:=catalog.marketplace_search_offers('اختبار الترقيم',0);
 ASSERT (SELECT array_agg((offer->>'id')::bigint ORDER BY ord)
         FROM jsonb_array_elements(rows) WITH ORDINALITY entry(offer,ord))=page_items[1:24];
 rows:=catalog.marketplace_search_offers('اختبار الترقيم',24);
 ASSERT jsonb_array_length(rows)=1 AND (rows->0->>'id')::bigint=page_items[25];
END;
$$;
ROLLBACK;
