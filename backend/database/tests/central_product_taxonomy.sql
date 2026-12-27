\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (92601),(92602),(92603);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('92601000-0000-4000-8000-000000000001',92601),('92602000-0000-4000-8000-000000000001',92602),
 ('92603000-0000-4000-8000-000000000001',92603);
INSERT INTO operators.operators(id,person_id,state) VALUES (92601,92601,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (92602,92602,'active'),(92603,92603,'active');
DO $$
DECLARE op uuid:='92601000-0000-4000-8000-000000000001';
 m uuid:='92602000-0000-4000-8000-000000000001'; other uuid:='92603000-0000-4000-8000-000000000001';
 root bigint; child bigint; storecat bigint; servicecat bigint; shopcat bigint; store bigint; product bigint; variant bigint; item bigint; proposal bigint;
 key uuid:=gen_random_uuid(); result jsonb; request bigint; requested_category bigint;
 payload jsonb:='{"nameAr":"تصنيف اختبار جذر","nameEn":"","aliases":[],"active":true,"parentId":null,"sortOrder":3,"icon":"grid"}';
 child_payload jsonb; ordering jsonb; reordered jsonb; stale jsonb;
BEGIN
 ASSERT catalog.manage_product_category(m,'create',0,key,NULL,payload) IS NULL;
 result:=catalog.manage_product_category(op,'create',0,key,NULL,payload);
 root:=(result->>'id')::bigint;
 ASSERT root>0 AND catalog.manage_product_category(op,'create',0,key,NULL,payload)=result;
 child_payload:=payload||jsonb_build_object('nameAr','تصنيف اختبار فرعي','parentId',root,'icon','tag');
 child:=(catalog.manage_product_category(op,'create',0,gen_random_uuid(),NULL,child_payload)->>'id')::bigint;
 ASSERT child>0;
 ASSERT catalog.manage_product_category(op,'update',root,NULL,1,payload||jsonb_build_object('parentId',child))='409';
 ASSERT catalog.manage_product_category(op,'update',root,NULL,1,payload||'{"active":false}')='409';
 ASSERT catalog.manage_product_category(op,'update',child,NULL,99,child_payload)='409';
 ASSERT catalog.manage_product_category(op,'update',child,NULL,1,child_payload||'{"icon":"invalid"}')='400';
 ASSERT (SELECT count(*) FROM jsonb_array_elements(catalog.public_product_categories(0)) x WHERE x->>'id'=child::text)=1;
 storecat:=(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='المطاعم');
 servicecat:=(SELECT id FROM merchants.discovery_categories WHERE destination='parcels');
 ASSERT servicecat IS NOT NULL;
 shopcat:=(SELECT (entry->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) entry
  WHERE entry->>'destination'='shopping' AND entry->>'nameAr'='الشراء من المواقع العالمية');
 ASSERT shopcat IS NOT NULL;
 ASSERT EXISTS(SELECT FROM merchants.discovery_categories WHERE name_ar='المطاعم' AND icon='restaurant');
 key:=gen_random_uuid();
 result:=merchants.manage_discovery_category(op,0,key,NULL,
  '{"nameAr":"خدمة اختبار","destination":"rides","icon":"map","sortOrder":1,"active":true}');
 ASSERT result->>'destination'='rides';
 ASSERT merchants.manage_discovery_category(op,0,key,NULL,
  '{"nameAr":"خدمة اختبار","destination":"rides","icon":"map","sortOrder":1,"active":true}')=result;
 ASSERT merchants.manage_discovery_category(m,0,gen_random_uuid(),NULL,
  '{"nameAr":"خدمة أخرى","destination":"rides","icon":"map","sortOrder":1,"active":true}') IS NULL;
 key:=gen_random_uuid();
 result:=merchants.manage_discovery_category(op,0,key,NULL,
  '{"nameAr":"تسوق اختبار","destination":"shopping","icon":"shopping-bag","sortOrder":2,"active":true}');
 ASSERT result->>'destination'='shopping';
 ASSERT merchants.manage_discovery_category(op,0,key,NULL,
  '{"nameAr":"تسوق اختبار","destination":"shopping","icon":"shopping-bag","sortOrder":2,"active":true}')=result;
 ASSERT merchants.manage_discovery_category(op,0,gen_random_uuid(),NULL,
  '{"nameAr":"لحوم اختبار","destination":"stores","icon":"meat","sortOrder":4,"active":true}')->>'icon'='meat';
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر اختبار التصنيف');
 ASSERT merchants.save_categorized_draft(other,store,1,'متجر اختبار التصنيف','مدينة','عنوان',storecat,'submitted')=0;
 ASSERT merchants.save_categorized_draft(m,store,1,'متجر اختبار التصنيف','مدينة','عنوان',NULL,'submitted')=-1;
 ASSERT merchants.save_categorized_draft(m,store,1,'متجر اختبار التصنيف','مدينة','عنوان',servicecat,'submitted')=-1;
 ASSERT merchants.save_categorized_draft(m,store,1,'متجر اختبار التصنيف','مدينة','عنوان',shopcat,'submitted')=-1;
 ASSERT merchants.save_categorized_draft(m,store,1,'متجر اختبار التصنيف','مدينة','عنوان',storecat,'submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 ASSERT (SELECT category_id FROM merchants.direct_stores WHERE id=store)=storecat;
 ASSERT merchants.assign_store_category(op,store,3,servicecat)='409';
 ASSERT merchants.manage_discovery_category(op,storecat,NULL,1,
  '{"nameAr":"المطاعم","destination":"rides","icon":"shopping-bag","sortOrder":10,"active":true}')='409';
 ASSERT merchants.set_marketplace_consent(m,store,1,true)=2;
 key:=gen_random_uuid();
 result:=catalog.submit_categorized_proposal(m,store,key,'store','منتج مصنف للاختبار','','قطعة','{}','',child);
 proposal:=(result->>'id')::bigint;
 ASSERT proposal>0 AND (result->>'categoryId')::bigint=child;
 ASSERT catalog.submit_categorized_proposal(m,store,key,'store','منتج مصنف للاختبار','','قطعة','{}','',root)='409';
 ASSERT catalog.submit_categorized_proposal(other,store,gen_random_uuid(),'store','آخر','','قطعة','{}','',child) IS NULL;
 result:=catalog.resolve_proposal(op,proposal,'create',0,'');
 variant:=(result->'variant'->>'variantId')::bigint;
 product:=(result->'variant'->>'productId')::bigint;
 ASSERT variant>0 AND (SELECT category_id FROM catalog.shared_products WHERE id=product)=child;
 key:=gen_random_uuid();
 result:=catalog.create_shared_catalogue_offer(m,store,variant,key,'قطعة',100,'YER',5,true);
 item:=(result->>'itemId')::bigint;
 ASSERT item>0;
 ASSERT catalog.public_offer_category(variant)->>'parentId'=root::text;
 ASSERT (SELECT count(*) FROM jsonb_array_elements(catalog.marketplace_category_offers(root,0)) x WHERE (x->>'id')::bigint=item)=1;
 ASSERT catalog.assign_product_category(m,product,1,root) IS NULL;
 ASSERT catalog.assign_product_category(op,product,1,NULL)='400';
 ASSERT catalog.manage_product_category(op,'update',child,NULL,1,child_payload||'{"active":false}')->>'revision'='2';
 ASSERT catalog.create_shared_catalogue_offer(m,store,variant,key,'قطعة',100,'YER',5,true)->>'itemId'=item::text;
 ASSERT catalog.create_shared_catalogue_offer(m,store,variant,gen_random_uuid(),'قطعة',100,'YER',5,true)='409';
 ASSERT catalog.marketplace_category_offers(root,0)='[]'::jsonb;
 ASSERT to_regprocedure('merchants.save_draft(uuid,bigint,bigint,text,text,text,text,text)') IS NULL;
 ASSERT NOT EXISTS(SELECT FROM information_schema.columns WHERE table_schema='merchants' AND table_name='store_drafts' AND column_name='activity');
 ASSERT NOT has_function_privilege('scope_runtime','catalog.submit_proposal(uuid,bigint,uuid,text,text,text,text,jsonb,text)','EXECUTE');
 key:=gen_random_uuid();
 result:=catalog.submit_category_request(m,store,key,'تصنيف مطلوب للاختبار',root);
 request:=(result->>'id')::bigint;
 ASSERT request>0 AND result->>'state'='pending';
 ASSERT catalog.submit_category_request(m,store,key,'تصنيف مطلوب للاختبار',root)=result;
 ASSERT catalog.submit_category_request(m,store,key,'اسم مختلف',root)='409';
 ASSERT catalog.submit_category_request(other,store,gen_random_uuid(),'غير مصرح',root) IS NULL;
 ASSERT catalog.category_request_page(other,store,0) IS NULL;
 ASSERT catalog.category_request_page(m,NULL,0) IS NULL;
 ASSERT catalog.resolve_category_request(m,request,1,'approve',NULL,'') IS NULL;
 ASSERT catalog.resolve_category_request(op,request,9,'approve',NULL,'')='409';
 result:=catalog.resolve_category_request(op,request,1,'approve',NULL,'');
 requested_category:=(result->>'categoryId')::bigint;
 ASSERT requested_category>0 AND result->>'state'='approved';
 ASSERT (SELECT parent_id FROM catalog.product_categories WHERE id=requested_category)=root;
 ASSERT catalog.resolve_category_request(op,request,1,'approve',NULL,'')='409';
 ASSERT catalog.submit_category_request(m,store,key,'تصنيف مطلوب للاختبار',root)=result;
 key:=gen_random_uuid();
 result:=catalog.submit_category_request(m,store,key,'طلب مرفوض للاختبار',NULL);
 request:=(result->>'id')::bigint;
 ASSERT catalog.resolve_category_request(op,request,1,'reject',NULL,'')='400';
 ASSERT catalog.resolve_category_request(op,request,1,'reject',NULL,'مكرر')->>'state'='rejected';
 key:=gen_random_uuid();
 request:=(catalog.submit_category_request(m,store,key,'طلب ربط للاختبار',NULL)->>'id')::bigint;
 ASSERT catalog.resolve_category_request(op,request,1,'approve',root,'')->>'categoryId'=root::text;
 ASSERT merchants.assign_store_category(m,store,3,storecat) IS NULL;
 ASSERT merchants.assign_store_category(op,store,3,storecat)->>'revision'='3';
 SELECT jsonb_agg(jsonb_build_object('id',id,'revision',revision::text) ORDER BY sort_order DESC,id DESC)
 INTO ordering FROM merchants.discovery_categories;
 ASSERT merchants.order_discovery_categories(m,ordering) IS NULL;
 ASSERT merchants.order_discovery_categories(op,jsonb_set(ordering,'{1}',ordering->0))='400';
 stale:=jsonb_set(ordering,'{0,revision}','"999999"');
 ASSERT merchants.order_discovery_categories(op,stale)='409';
 ASSERT merchants.order_discovery_categories(op,ordering||jsonb_build_array(ordering->0))='409';
 reordered:=merchants.order_discovery_categories(op,ordering);
 ASSERT reordered->0->>'id'=ordering->0->>'id' AND reordered->0->>'sortOrder'='0';
 ASSERT reordered->1->>'id'=ordering->1->>'id' AND reordered->1->>'sortOrder'='100';
 ASSERT merchants.order_discovery_categories(op,ordering)='409';
 ASSERT EXISTS(SELECT FROM merchants.discovery_category_events WHERE actor=op AND previous IS NOT NULL);
 -- A full registry from before assisted shopping can still be ordered.
 INSERT INTO merchants.discovery_categories(name_ar,destination,icon,sort_order,active)
 SELECT 'تصنيف سعة '||n,'stores','grid',0,true
 FROM generate_series(1,101-(SELECT count(*)::integer FROM merchants.discovery_categories)) n;
 ASSERT jsonb_array_length(merchants.discovery_category_page(NULL,false))=101;
 SELECT jsonb_agg(jsonb_build_object('id',id,'revision',revision::text) ORDER BY id)
 INTO ordering FROM merchants.discovery_categories;
 reordered:=merchants.order_discovery_categories(op,ordering);
 ASSERT jsonb_array_length(reordered)=101 AND reordered->100->>'sortOrder'='10000';
 ASSERT merchants.manage_discovery_category(op,0,gen_random_uuid(),NULL,
  '{"nameAr":"تصنيف زائد","destination":"shopping","icon":"shopping-bag","sortOrder":1,"active":true}')='409';
END;
$$;
ROLLBACK;
