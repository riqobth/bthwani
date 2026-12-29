-- Three synthetic Catalogue identities with real Store Offers for comparison.
DO $$
DECLARE merchant uuid; reviewer uuid; shop bigint; category bigint; product jsonb; offer jsonb; row record;
BEGIN
 SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
 SELECT l.provider_subject INTO STRICT reviewer FROM identity.identity_links l
  JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
 SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
 SELECT id INTO STRICT category FROM catalog.product_categories WHERE name_ar='تصنيف مخبز التجربة' AND active;
 FOR row IN SELECT * FROM (VALUES
  ('00000000-0000-4000-8000-00000000d0a0'::uuid,'00000000-0000-4000-8000-00000000d0a1'::uuid,
   'مقارنة عسل تجريبي','عبوة', '{"المنشأ":"محلي","الحجم":"500 مل"}'::jsonb,1200,false),
  ('00000000-0000-4000-8000-00000000d0a2'::uuid,'00000000-0000-4000-8000-00000000d0a3'::uuid,
   'مقارنة مربى تجريبي','عبوة', '{"المنشأ":"محلي","الحجم":"250 مل"}'::jsonb,800,false),
  ('00000000-0000-4000-8000-00000000d0a4'::uuid,'00000000-0000-4000-8000-00000000d0a5'::uuid,
   'مقارنة تمر تجريبي','كغ', '{"المنشأ":"محلي"}'::jsonb,200,true)
 ) AS fixture(product_key,offer_key,title,unit,attrs,price,measured) LOOP
  product:=catalog.create_categorized_public_product(reviewer,row.product_key,category,row.title,'',row.unit,row.attrs,'');
  IF jsonb_typeof(product) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Synthetic comparison product failed'; END IF;
  IF row.measured THEN
   offer:=catalog.create_variable_sale_offer(merchant,shop,(product->>'variantId')::bigint,row.offer_key,'mass',row.price,'YER',10000,true);
  ELSE
   offer:=catalog.create_catalogue_offer(merchant,shop,(product->>'variantId')::bigint,row.offer_key,row.unit,row.price,'YER',5,true);
  END IF;
  IF jsonb_typeof(offer) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Synthetic comparison Offer failed'; END IF;
 END LOOP;
END;
$$;
