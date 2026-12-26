\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (1987701),(1987702);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('19877010-0000-4000-8000-000000000001',1987701),
 ('19877020-0000-4000-8000-000000000001',1987702);
INSERT INTO operators.operators(id,person_id,state) VALUES (1987701,1987701,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (1987702,1987702,'active');
DO $$
DECLARE
 op uuid:='19877010-0000-4000-8000-000000000001';
 m uuid:='19877020-0000-4000-8000-000000000001';
 s bigint; other_store bigint; draft bigint; product bigint; variant bigint; category bigint; store_category bigint;
 anchor bigint; late_anchor bigint; other_offer bigint; draft_offer bigint; private_offer bigint;
 hidden bigint; empty_offer bigint; unrelated bigint; i integer; j jsonb;
 first_page jsonb; next_page jsonb; private_page jsonb; flagged bigint[];
BEGIN
 s:=merchants.create_draft(m,gen_random_uuid(),'متجر الخيارات');
 other_store:=merchants.create_draft(m,gen_random_uuid(),'متجر آخر');
 draft:=merchants.create_draft(m,gen_random_uuid(),'متجر مسودة');
 j:=catalog.manage_product_category(op,'create',0,gen_random_uuid(),NULL,
  '{"nameAr":"تصنيف الخيارات","nameEn":"Product options","aliases":[],"active":true,"parentId":null,"sortOrder":100,"icon":"layers"}');
 category:=(j->>'id')::bigint;
 j:=catalog.create_categorized_shared_product(op,gen_random_uuid(),category,'حليب الخيارات','','لتر','{}','');
 product:=(j->>'productId')::bigint; variant:=(j->>'variantId')::bigint;
 j:=catalog.create_shared_catalogue_offer(m,s,variant,gen_random_uuid(),'عبوة',300,'YER',10,true);
 anchor:=(j->>'itemId')::bigint;
 j:=catalog.create_shared_catalogue_offer(m,other_store,variant,gen_random_uuid(),'عبوة',400,'YER',10,true);
 other_offer:=(j->>'itemId')::bigint;
 j:=catalog.create_shared_catalogue_offer(m,draft,variant,gen_random_uuid(),'عبوة',400,'YER',10,true);
 draft_offer:=(j->>'itemId')::bigint;
 FOR i IN 1..26 LOOP
  j:=catalog.add_shared_product_variant(op,product,i+1,'حليب الخيارات','','حجم '||i,'{}','');
  ASSERT (j->>'productId')::bigint=product;
  j:=catalog.create_shared_catalogue_offer(m,s,(j->>'variantId')::bigint,gen_random_uuid(),'عبوة',300+i,'YER',
    CASE WHEN i=25 THEN 0 ELSE 10 END,i<>26);
  ASSERT j->>'itemId' IS NOT NULL;
  IF i=24 THEN late_anchor:=(j->>'itemId')::bigint; END IF;
  IF i=25 THEN empty_offer:=(j->>'itemId')::bigint; END IF;
  IF i=26 THEN hidden:=(j->>'itemId')::bigint; END IF;
 END LOOP;
 private_offer:=catalog.create_item(m,s,gen_random_uuid(),'حليب الخيارات','عبوة',300,'YER',10,true);
 j:=catalog.create_categorized_shared_product(op,gen_random_uuid(),category,'حليب مختلف','','لتر','{}','');
 j:=catalog.create_shared_catalogue_offer(m,s,(j->>'variantId')::bigint,gen_random_uuid(),'عبوة',500,'YER',10,true);
 unrelated:=(j->>'itemId')::bigint;
 SELECT id INTO store_category FROM merchants.discovery_categories WHERE destination='stores' AND active ORDER BY id LIMIT 1;
 ASSERT merchants.save_categorized_draft(m,s,1,'متجر الخيارات','مدينة','شارع',store_category,'submitted')=2;
 ASSERT merchants.review_submission(op,s,2,'publish','')=3;
 ASSERT merchants.save_categorized_draft(m,other_store,1,'متجر آخر','مدينة','شارع',store_category,'submitted')=2;
 ASSERT merchants.review_submission(op,other_store,2,'publish','')=3;
 first_page:=catalog.public_related_catalogue(s,anchor,0);
 ASSERT jsonb_array_length(first_page)=24;
 ASSERT (first_page->0->>'id')::bigint=anchor;
 ASSERT first_page->0->>'productTitle'='حليب الخيارات' AND first_page->0->>'optionLabel'='لتر';
 next_page:=catalog.public_related_catalogue(s,anchor,(first_page->23->>'id')::bigint);
 ASSERT jsonb_array_length(next_page)=1;
 ASSERT (next_page->0->>'id')::bigint>(first_page->23->>'id')::bigint;
 ASSERT catalog.public_related_catalogue(s,anchor,(next_page->0->>'id')::bigint)='[]'::jsonb;
 first_page:=catalog.public_related_catalogue(s,late_anchor,0);
 ASSERT jsonb_array_length(first_page)=24 AND EXISTS(
  SELECT FROM jsonb_array_elements(first_page) x WHERE (x->>'id')::bigint=late_anchor);
 next_page:=catalog.public_related_catalogue(s,late_anchor,(first_page->22->>'id')::bigint);
 ASSERT jsonb_array_length(next_page)=1 AND (next_page->0->>'id')::bigint<>late_anchor;
 ASSERT catalog.public_related_catalogue(s,other_offer,0) IS NULL;
 ASSERT catalog.public_related_catalogue(draft,draft_offer,0) IS NULL;
 ASSERT catalog.public_related_catalogue(s,empty_offer,0) IS NULL;
 ASSERT catalog.public_related_catalogue(s,hidden,0) IS NULL;
 flagged:=catalog.public_offer_option_ids(s,ARRAY[anchor,late_anchor,private_offer,other_offer,empty_offer,hidden,unrelated]);
 ASSERT flagged=ARRAY[anchor,late_anchor];
 ASSERT catalog.public_offer_option_ids(draft,ARRAY[draft_offer])=ARRAY[]::bigint[];
 private_page:=catalog.public_related_catalogue(s,private_offer,0);
 ASSERT jsonb_array_length(private_page)=1 AND (private_page->0->>'id')::bigint=private_offer;
 ASSERT NOT (private_page->0 ? 'productTitle') AND NOT (private_page->0 ? 'optionLabel');
 ASSERT jsonb_array_length(catalog.public_related_catalogue(s,unrelated,0))=1;
END $$;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 ASSERT has_function_privilege('scope_runtime','catalog.public_related_catalogue(bigint,bigint,bigint)','EXECUTE');
 ASSERT has_function_privilege('scope_runtime','catalog.public_offer_option_ids(bigint,bigint[])','EXECUTE');
 ASSERT NOT has_function_privilege('scope_runtime','catalog.public_catalogue_selection(bigint,bigint,bigint[])','EXECUTE');
END $$;
ROLLBACK;
