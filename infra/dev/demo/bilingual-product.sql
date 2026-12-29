-- Reuse the comparison offers and add synthetic bilingual content.
DO $$
DECLARE reviewer uuid; merchant uuid; shop bigint; category bigint; p record; result jsonb; private_product bigint; pending_id bigint;
BEGIN
 SELECT l.provider_subject INTO STRICT reviewer FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
 SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
 SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
 SELECT id INTO STRICT category FROM catalog.product_categories WHERE name_ar='تصنيف مخبز التجربة' AND active;
 FOR p IN SELECT * FROM catalog.products WHERE title IN ('مقارنة عسل تجريبي','مقارنة تمر تجريبي') AND scope_store_id IS NULL LOOP
  result:=catalog.update_product_content(reviewer,NULL,p.id,p.revision,
   CASE WHEN p.title='مقارنة عسل تجريبي'
   THEN '{"nameEn":"Synthetic honey","descriptionAr":"عسل محلي تجريبي","descriptionEn":"Synthetic local honey"}'::jsonb
   ELSE '{"nameEn":"Synthetic dates","descriptionAr":"تمر محلي تجريبي","descriptionEn":"Synthetic local dates"}'::jsonb END);
  IF jsonb_typeof(result)<>'object' THEN RAISE EXCEPTION 'Synthetic product content failed'; END IF;
 END LOOP;
 result:=catalog.submit_proposal_content(merchant,shop,'00000000-0000-4000-8000-00000000d0b0','store',
  'قهوة ترجمة تجريبية','','كيس','{}','',category,
  '{"nameEn":"Synthetic coffee","descriptionAr":"قهوة تجريبية","descriptionEn":"Synthetic coffee beans"}');
 IF jsonb_typeof(result)<>'object' THEN RAISE EXCEPTION 'Synthetic content proposal failed'; END IF;
 result:=catalog.resolve_proposal(reviewer,(result->>'id')::bigint,'create',0,'');
 IF jsonb_typeof(result)<>'object' THEN RAISE EXCEPTION 'Synthetic content approval failed'; END IF;
 private_product:=(result->'variant'->>'productId')::bigint;
 FOR pending_id IN SELECT id FROM catalog.catalogue_proposals WHERE promotion_product_id=private_product AND state='pending' LOOP
  PERFORM catalog.resolve_proposal(reviewer,pending_id,'reject',0,'إعادة ضبط السيناريو التجريبي');
 END LOOP;
 result:=catalog.update_product_content(merchant,shop,(result->'variant'->>'productId')::bigint,
  (result->'variant'->>'revision')::bigint,
  '{"nameEn":"Synthetic coffee","descriptionAr":"قهوة تجريبية","descriptionEn":"Synthetic coffee beans"}');
 IF jsonb_typeof(result)<>'object' THEN RAISE EXCEPTION 'Synthetic private content reset failed'; END IF;
END;
$$;
