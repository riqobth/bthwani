-- Synthetic identities for a partial Merchant import and a concurrent offer.
DO $$
DECLARE merchant uuid; reviewer uuid; shop bigint; category bigint; product jsonb; offer jsonb; row record;
BEGIN
 SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
 SELECT l.provider_subject INTO STRICT reviewer FROM identity.identity_links l
  JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
 SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
 SELECT id INTO STRICT category FROM catalog.product_categories WHERE name_ar='تصنيف مخبز التجربة' AND active;
 FOR row IN SELECT * FROM (VALUES
  ('00000000-0000-4000-8000-00000000d1a0'::uuid,'استيراد تجريبي أول'),
  ('00000000-0000-4000-8000-00000000d1a1'::uuid,'استيراد تجريبي ثان'),
  ('00000000-0000-4000-8000-00000000d1a2'::uuid,'استيراد تجريبي ثالث')
 ) AS fixture(key,title) LOOP
  product:=catalog.create_categorized_public_product(reviewer,row.key,category,row.title,'','قطعة','{}','');
  IF jsonb_typeof(product) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Synthetic import product failed'; END IF;
  IF row.title='استيراد تجريبي ثالث' THEN
   offer:=catalog.create_catalogue_offer(merchant,shop,(product->>'variantId')::bigint,
    '00000000-0000-4000-8000-00000000d1a3','قطعة',100,'YER',5,true);
   IF jsonb_typeof(offer) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Synthetic import offer failed'; END IF;
  END IF;
 END LOOP;
END;
$$;
