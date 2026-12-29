BEGIN;
INSERT INTO identity.people(id) VALUES (907001);
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES ('00000000-0000-4000-8000-000000907002',902002),
        ('00000000-0000-4000-8000-000000907001',907001);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (902002,902002);
INSERT INTO operators.operators(id,person_id,state) VALUES (907001,907001,'active');
DO $$
DECLARE
 merchant uuid:='00000000-0000-4000-8000-000000907002';
 reviewer uuid:='00000000-0000-4000-8000-000000907001';
 outsider uuid:='00000000-0000-4000-8000-000000907099';
 key uuid:='00000000-0000-4000-8000-000000907003';
 content jsonb:='{"nameEn":"Mountain coffee","descriptionAr":"قهوة محلية","descriptionEn":"Local coffee"}';
 changed jsonb:='{"nameEn":"Mountain coffee","descriptionAr":"قهوة جديدة","descriptionEn":"New coffee"}';
 category jsonb; proposal jsonb; product jsonb; result jsonb; promotion jsonb;
 product_id bigint; variant_id bigint; item bigint; measured bigint; rev bigint; item_rev bigint;
BEGIN
 IF catalog.valid_product_content('{"nameEn":"x","descriptionAr":"bad\ttext","descriptionEn":""}') IS TRUE
  OR catalog.valid_product_content('{"nameEn":"x","descriptionAr":"","descriptionEn":"","extra":""}') IS TRUE
  OR catalog.valid_product_content('{"nameEn":"x","descriptionAr":"line\nline","descriptionEn":""}') IS NOT TRUE
 THEN RAISE EXCEPTION 'Invalid text validation'; END IF;
 category:=catalog.manage_product_category(reviewer,'create',0,'00000000-0000-4000-8000-000000907004',NULL,
  '{"nameAr":"قهوة اختبار","nameEn":"","aliases":[],"active":true,"parentId":null,"sortOrder":0,"icon":"grid"}');
 proposal:=catalog.submit_proposal_content(merchant,902002,key,'store','قهوة جبلية','','كيس','{}','',
  (category->>'id')::bigint,content);
 IF proposal->'content' IS DISTINCT FROM content OR
  catalog.submit_proposal_content(merchant,902002,key,'store','قهوة جبلية','','كيس','{}','',
  (category->>'id')::bigint,changed)<>'409'::jsonb OR
  catalog.submit_proposal_content(outsider,902002,key,'store','قهوة جبلية','','كيس','{}','',
  (category->>'id')::bigint,content) IS NOT NULL
 THEN RAISE EXCEPTION 'Proposal content replay or authorization failed'; END IF;
 result:=catalog.resolve_proposal(reviewer,(proposal->>'id')::bigint,'create',0,'');
 product:=result->'variant'; product_id:=(product->>'productId')::bigint; variant_id:=(product->>'variantId')::bigint;
 IF product->'content' IS DISTINCT FROM content OR (product->>'scopeStoreId')::bigint<>902002
 THEN RAISE EXCEPTION 'Product content lost on approval: %',result; END IF;
 rev:=(product->>'revision')::bigint;
 IF catalog.update_product_content(outsider,902002,product_id,rev,changed) IS NOT NULL
  OR catalog.update_product_content(merchant,NULL,product_id,rev,changed) IS NOT NULL
  OR catalog.update_product_content(reviewer,NULL,product_id,rev,changed)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Product content scope failed'; END IF;
 result:=catalog.create_catalogue_offer(merchant,902002,variant_id,'00000000-0000-4000-8000-000000907005',
  'كيس',100,'USD',5,true);
 item:=(result->>'itemId')::bigint;
 -- A measured Offer owns a separate stock identity from the fixed Offer.
 result:=catalog.create_categorized_public_product(reviewer,'00000000-0000-4000-8000-000000907009',
  (category->>'id')::bigint,'قهوة مقاسة','','كغ','{}','');
 IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Measured product creation failed: %',result; END IF;
 PERFORM catalog.update_product_content(reviewer,NULL,(result->>'productId')::bigint,
  (result->>'revision')::bigint,changed);
 result:=catalog.create_variable_sale_offer(merchant,902002,(result->>'variantId')::bigint,
  '00000000-0000-4000-8000-000000907006','mass',200,'USD',10000,true);
 IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Measured offer creation failed: %',result; END IF;
 measured:=(result->>'itemId')::bigint;
 SELECT revision INTO item_rev FROM catalog.store_items WHERE id=item;
 IF catalog.request_promotion_checked(merchant,902002,'00000000-0000-4000-8000-000000907007',variant_id,true,rev+1)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Stale consent accepted'; END IF;
 promotion:=catalog.request_promotion_checked(merchant,902002,'00000000-0000-4000-8000-000000907007',variant_id,true,rev);
 IF promotion->'content' IS DISTINCT FROM content THEN RAISE EXCEPTION 'Consent content missing'; END IF;
 result:=catalog.update_product_content(merchant,902002,product_id,rev,changed);
 IF result->>'revision' IS DISTINCT FROM (rev+1)::text OR
  (SELECT revision FROM catalog.store_items WHERE id=item)<>item_rev+1 OR
  catalog.update_product_content(merchant,902002,product_id,rev,content)<>'409'::jsonb OR
  catalog.resolve_proposal(reviewer,(promotion->>'id')::bigint,'create',0,'')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Revision or consent protection failed'; END IF;
 IF catalog.public_offer_comparison(902003,item)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Product disclosed across Stores'; END IF;
 -- Publication requires an explicit new consent after the stale request is rejected.
 PERFORM catalog.resolve_proposal(reviewer,(promotion->>'id')::bigint,'reject',0,'تغيرت البيانات');
 promotion:=catalog.request_promotion(merchant,902002,'00000000-0000-4000-8000-000000907008',variant_id,true);
 result:=catalog.resolve_proposal(reviewer,(promotion->>'id')::bigint,'create',0,'');
 IF result->'variant'->'content' IS DISTINCT FROM changed THEN RAISE EXCEPTION 'Publication content lost'; END IF;
 IF (SELECT offer->'content' FROM catalog.public_store_items WHERE id=item) IS DISTINCT FROM changed
 THEN RAISE EXCEPTION 'Fixed bilingual projection failed'; END IF;
 IF catalog.public_variable_offer(902002,measured)->'content' IS DISTINCT FROM changed
 THEN RAISE EXCEPTION 'Measured bilingual projection failed'; END IF;
 IF jsonb_array_length(catalog.search_public_store_catalogue(902002,'Mountain coffee'))<1
 THEN RAISE EXCEPTION 'Store bilingual search failed'; END IF;
 UPDATE merchants.store_drafts SET marketplace_consent=true WHERE store_id=902002;
 IF jsonb_array_length(catalog.discovery_search_offers('Mountain coffee',0))<1
 THEN RAISE EXCEPTION 'Discovery bilingual search failed'; END IF;
 proposal:=catalog.submit_proposal_content(merchant,902002,'00000000-0000-4000-8000-000000907010',
  'shared','قهوة جبلية','','علبة','{}','',(category->>'id')::bigint,content);
 IF jsonb_typeof(proposal) IS DISTINCT FROM 'object' OR
  catalog.resolve_proposal(reviewer,(proposal->>'id')::bigint,'create',0,'')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Mismatched existing product content was overwritten'; END IF;
 IF jsonb_array_length(catalog.catalogue_page(merchant,902002,'Mountain coffee',0))<1
 THEN RAISE EXCEPTION 'Catalogue English search failed'; END IF;
 IF catalog.update_product_content(merchant,NULL,product_id,(result->'variant'->>'revision')::bigint,content) IS NOT NULL
 THEN RAISE EXCEPTION 'Merchant edited shared product'; END IF;
END;
$$;
ROLLBACK;
